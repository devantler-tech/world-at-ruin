//go:build war_spire_trial && linux

package spiretrial

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"math/big"
	"mime"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

type witnessDiscovery struct {
	fixture *nativeFixture
	client  *http.Client
	cert    string
	key     string
}

type witnessDiscoveryResponse struct {
	keysPath   string
	metadata   []byte
	publicKeys []byte
}

func newWitnessDiscovery(fixture *nativeFixture) *witnessDiscovery {
	fixture.t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		fixture.t.Fatal(err)
	}
	now := time.Now()
	template := &x509.Certificate{
		SerialNumber: big.NewInt(1),
		NotBefore:    now.Add(-time.Minute), NotAfter: now.Add(5 * time.Minute),
		IPAddresses: []net.IP{net.IPv4(127, 0, 0, 1)},
		KeyUsage:    x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	certDER, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		fixture.t.Fatal(err)
	}
	keyDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		fixture.t.Fatal(err)
	}
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: certDER})
	d := &witnessDiscovery{
		fixture: fixture,
		cert:    filepath.Join(fixture.dir, "witness-server.pem"),
		key:     filepath.Join(fixture.dir, "witness-server-key.pem"),
	}
	d.write(d.cert, cert, 0644)
	d.write(d.key, pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER}), 0600)
	roots := x509.NewCertPool()
	if !roots.AppendCertsFromPEM(cert) {
		fixture.t.Fatal("cannot trust the isolated discovery certificate")
	}
	d.client = &http.Client{
		Timeout: time.Second,
		Transport: &http.Transport{
			DisableKeepAlives: true,
			TLSClientConfig:   &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS13},
		},
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	return d
}

func (d *witnessDiscovery) write(path string, contents []byte, mode os.FileMode) {
	d.fixture.t.Helper()
	if err := os.WriteFile(path, contents, mode); err != nil {
		d.fixture.t.Fatal(err)
	}
}

func (d *witnessDiscovery) start(name string, issuer nativeIssuer, endpoint, expectedIssuer string) *ownedProcess {
	d.fixture.t.Helper()
	dir := filepath.Join(d.fixture.dir, name+"-discovery")
	if err := os.Mkdir(dir, 0700); err != nil {
		d.fixture.t.Fatal(err)
	}
	const configName = "provider.conf"
	body := fmt.Sprintf(`log_level = "error"
domains = ["127.0.0.1"]
jwt_issuer = %q
jwks_uri = %q
serving_cert_file {
  addr = %q
  cert_file_path = %q
  key_file_path = %q
}
server_api {
  address = %q
}
`, expectedIssuer, endpoint+"/keys", strings.TrimPrefix(endpoint, "https://"),
		d.cert, d.key, "unix://"+filepath.Join(issuer.private, "server", "api.sock"))
	d.write(filepath.Join(dir, configName), []byte(body), 0600)
	cmd := exec.CommandContext(d.fixture.ctx, "/opt/spire/bin/oidc-discovery-provider", "-config", configName)
	cmd.Dir = dir
	return d.fixture.start(cmd)
}

func (d *witnessDiscovery) fetch(name, endpoint, expectedIssuer string) witnessDiscoveryResponse {
	d.fixture.t.Helper()
	ctx, cancel := context.WithTimeout(d.fixture.ctx, 12*time.Second)
	defer cancel()
	var document struct {
		Issuer string `json:"issuer"`
		JWKS   string `json:"jwks_uri"`
	}
	metadataURL := endpoint + "/.well-known/openid-configuration"
	var metadata []byte
	for {
		data, err := d.get(ctx, metadataURL)
		if err == nil {
			if json.Unmarshal(data, &document) != nil || document.Issuer != expectedIssuer ||
				document.JWKS != endpoint+"/keys" {
				d.fixture.t.Fatal("discovery advertised an unexpected issuer or JWKS URL")
			}
			metadata = data
			break
		}
		select {
		case <-ctx.Done():
			d.fixture.t.Fatal("the isolated HTTPS discovery endpoint did not become ready")
		case <-time.After(100 * time.Millisecond):
		}
	}
	keys, err := d.get(ctx, document.JWKS)
	if err != nil {
		d.fixture.t.Fatal("cannot retrieve the pinned discovery JWKS over HTTPS")
	}
	publicKeys, err := witnessPublicKeys(keys)
	if err != nil {
		d.fixture.t.Fatal(err)
	}
	publicBundle := filepath.Join(d.fixture.dir, name+"-witness-jwks.json")
	d.write(publicBundle, publicKeys, 0644)
	return witnessDiscoveryResponse{keysPath: publicBundle, metadata: metadata, publicKeys: publicKeys}
}

func (d *witnessDiscovery) get(ctx context.Context, endpoint string) ([]byte, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	response, err := d.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer func() { _ = response.Body.Close() }()
	if response.StatusCode != http.StatusOK {
		return nil, errors.New("discovery response refused")
	}
	mediaType, _, err := mime.ParseMediaType(response.Header.Get("Content-Type"))
	if err != nil || mediaType != "application/json" {
		return nil, errors.New("discovery response did not declare JSON")
	}
	const limit = 32 << 10
	data, err := io.ReadAll(io.LimitReader(response.Body, limit+1))
	if err != nil || len(data) == 0 || len(data) > limit {
		return nil, errors.New("discovery response out of bounds")
	}
	return data, nil
}

func (d *witnessDiscovery) requireRetired(endpoint string) {
	d.fixture.t.Helper()
	_, err := d.get(d.fixture.ctx, endpoint+"/.well-known/openid-configuration")
	if !errors.Is(err, syscall.ECONNREFUSED) {
		d.fixture.t.Fatal("the retired discovery socket did not refuse a fresh connection")
	}
}
