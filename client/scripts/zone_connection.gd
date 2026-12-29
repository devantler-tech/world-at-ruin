class_name ZoneConnection
extends RefCounted
## The client half of the live replication link (issue #244, epic #4).
##
## `WireCodec` decodes the zone server's frames and `ReplicaStore` folds them
## into an entity table, but until now nothing opened a socket, so neither was
## reachable from the running game. This is that missing pump: it owns the
## connection lifecycle, drains whatever the transport delivers, and drives
## every frame through `WireCodec.decode` then `ReplicaStore.apply`.
##
## It selects wire v2 in
## the authenticated WebSocket handshake; servers retain omitted headers as
## v1, so old clients remain serviceable during protocol expansion. Payload
## semantics stay pinned by cross-tier goldens; this class only decides WHEN
## to feed them and WHAT to do when they refuse.
## With WAR_ZONE_MOVEMENT=1 the movement link owns a ZoneMovement sender
## and ACK state. It retains v3 for movement alone. Main requests v4 for
## the predicted trial so each replica carries its server-assigned kind.
##
## ## The transport seam
##
## The transport is injected, and its contract is deliberately the subset of
## `WebSocketPeer` this class uses: exactly the methods named in
## `REQUIRED_TRANSPORT_METHODS`. That constant is the single statement of the
## contract — repeating the list in prose is how it silently goes stale, which
## it already had by the time the buffer and message-type methods were added.
## Because that IS the engine's own API, the shipped transport is a plain
## `WebSocketPeer` with no adapter in between (nothing can drift between an
## adapter and the real socket), while a test can pass a scripted fake that
## yields chosen frames and ready-states with no server and no network. The
## same path-injection pivot `character_store.gd` uses for saves.
##
## A transport missing any of those methods is refused at construction rather
## than failing later inside `poll`, where the cause would be far from the
## mistake.
##
## ## Fail-closed
##
## A refusal from either the decoder or the store means the stream and our
## view of the world have diverged. There is no safe way to keep folding
## across that: the wire contract is ordered, so every later frame is stated
## relative to a base we no longer share. So any STREAM refusal is terminal
## for the connection — the socket is closed, the error class is recorded, and
## the table is left exactly as it was (`ReplicaStore.apply` is atomic, proven
## by its own suite).
##
## A refused START is classified by whether anything is actually wrong. A bad
## url, a non-TLS scheme, a missing token or a transport that refused to open
## are all misconfigurations, and land in `FAILED` under their own class. A
## transport that is merely BUSY — still connected, or still finishing a close
## handshake — is not a fault at all: it records `ERR_STATE`, leaves the
## lifecycle untouched, and resolves itself under `poll()`. Failing there would
## turn "a poll too early" into a terminal state and would overwrite the real
## error class of a connection that had already failed for a genuine reason.
##
## Terminal is not wedged. `FAILED` and `CLOSED` are both observable, and
## `connect_to` may be called again from either: a reconnect starts a FRESH
## store, because recovery means receiving a new join snapshot as the new
## base, never resuming against a stale table.
##
## ## Admission
##
## `server/zonesock/hub.go` runs admission BEFORE the upgrade and answers 401
## to any request without an `Authorization: Bearer <allocation-token>`
## header, so a connection that does not carry one can never reach `LIVE`
## against our own server. The token comes from `WAR_ZONE_TOKEN` and is sent
## as a handshake header; its absence is refused here, at the point of the
## mistake, rather than surfacing later as an opaque transport close. The
## token value is never written into an error detail or a log — only the name
## of the variable that should hold it.
##
## ## Transport security
##
## `docs/design/zone-transport.md` settles WebSocket over TLS as THE
## client-to-zone transport, so only `wss://` is accepted. A plaintext `ws://`
## endpoint would put the allocation token and the whole authoritative stream
## on the wire in clear, which is exactly what the bearer header above makes
## worth stealing.
##
## ## Closing is not instantaneous
##
## `WebSocketPeer.close()` starts a close HANDSHAKE: the peer stays in
## `STATE_CLOSING` and must keep being polled before it reaches
## `STATE_CLOSED`. So a socket we have closed still needs `poll()`, and a
## reconnect must wait for that to finish — calling `connect_to_url` on a peer
## that is still closing reuses a transport that is not free yet. The wrapper
## therefore keeps pumping a closing transport regardless of its own state,
## and refuses a reconnect until the handshake has completed.
##
## ## Default-off
##
## Off unless `WAR_ZONE_URL` names a zone. With it unset — every shipped boot
## today — nothing here runs and the client behaves exactly as it did before.

## Opt-in environment variable. Its VALUE is the zone URL, so naming a zone
## is itself the opt-in; unset or empty means disabled.
const ZONE_URL_ENV := "WAR_ZONE_URL"

## The allocation token the zone server's admission step requires. Its VALUE is
## a credential: it is never echoed into an error detail or a log.
const ZONE_TOKEN_ENV := "WAR_ZONE_TOKEN"

## Explicit operator-only loopback tunnel: the certificate still authenticates
## this DNS name using system trust. Empty preserves the ordinary URL identity.
const ZONE_TLS_SERVER_NAME_ENV := "WAR_ZONE_TLS_SERVER_NAME"

## Negotiates the newest protocol with zonesock. Older clients omit this
## header and are deliberately retained on wire v1 during expansion.
const WIRE_VERSION_HEADER := "X-WAR-Wire-Version"

## The only accepted URL scheme, per `docs/design/zone-transport.md`.
const URL_SCHEME := "wss://"

## Lifecycle. `LIVE` is the only state in which frames are consumed.
enum State {
	DISCONNECTED,  ## constructed, never connected
	CONNECTING,    ## handshake in flight
	LIVE,          ## open; frames are being folded
	CLOSING,       ## we closed it; the close handshake is still in flight
	CLOSED,        ## closed cleanly, by us or by the peer
	FAILED,        ## terminal: see error()/error_detail()
}

## Error classes. String constants like `WireCodec.ERR_*` / `ReplicaStore.ERR_*`
## so a caller can classify a failure without string-matching details. A
## refusal from the decoder or the store is surfaced under ITS OWN class, not
## re-labelled here — the caller learns what actually diverged.
const ERR_TRANSPORT := "transport"  # transport does not satisfy the contract
const ERR_URL := "url"              # empty/blank url
const ERR_SCHEME := "scheme"        # url is not wss://
const ERR_TOKEN := "token"          # no allocation token to present at admission
const ERR_STATE := "state"          # connect_to while already busy or still closing
const ERR_OPEN := "open"            # transport refused to open the url
const ERR_HANDSHAKE := "handshake"  # peer closed before the socket ever opened
const ERR_TEXT := "text"            # a TEXT message; the ADR settles binary
const ERR_TLS := "tls"              # invalid explicit loopback TLS identity
const ERR_MOVEMENT_TRANSPORT := "movement_transport"

## Worst-case size of one frame the decoder would ACCEPT, derived from the
## codec's own caps so the two cannot drift apart. A delta carries three
## independently-capped lists: `entered` and `moved` at `ENTITY_STATE_SIZE`
## bytes each, and `left` at one 8-byte id each. The trailing allowance covers
## the fixed header (version, kind, tick, observer and the three counts).
##
## This governs whether a legal frame can be received at all. Godot's default
## inbound buffer is 65,535 bytes — under a fortieth of this — so a large join
## or resync snapshot would be dropped by the transport before `WireCodec` ever
## saw it, and a correct server talking to a correct client would fail to
## converge with nothing in either log to say why.
const MAX_FRAME_BYTES := (
	WireCodec.MAX_ENTITIES * (WireCodec.ENTITY_STATE_SIZE * 2 + 8)
	+ WireCodec.MAX_CASTS * (WireCodec.ACTIVE_CAST_SIZE + 8)
	+ 96
)

## The transport contract: exactly the `WebSocketPeer` methods used below.
const REQUIRED_TRANSPORT_METHODS: Array[String] = [
	"connect_to_url",
	"poll",
	"get_ready_state",
	"get_available_packet_count",
	"get_packet",
	"was_string_packet",
	"set_inbound_buffer_size",
	"close",
	"set_handshake_headers",
]
const MOVEMENT_TRANSPORT_METHODS: Array[String] = [
	"put_packet", "set_outbound_buffer_size", "get_current_outbound_buffered_amount",
]

var _transport: Object = null
var _store: ReplicaStore = null
var _state: State = State.DISCONNECTED
var _error := ""
var _error_detail := ""
var _frames_applied := 0
## True while a requested or observed close handshake is still in flight,
## until the transport reaches `STATE_CLOSED`. Tracked separately from `_state` because
## the two are orthogonal: a FAILED connection's socket is still closing, and
## it still has to be polled for that to finish.
var _transport_closing := false
var _wire_version := WireCodec.VERSION
var _movement: ZoneMovement = null


## Whether a zone was named, i.e. whether the client should connect at all.
static func is_enabled() -> bool:
	return not zone_url().is_empty()


## The configured zone URL, or "" when the feature is off.
static func zone_url() -> String:
	return OS.get_environment(ZONE_URL_ENV).strip_edges()


## The configured allocation token, or "" when none was supplied. The VALUE is
## a credential — callers must not log it.
static func zone_token() -> String:
	return OS.get_environment(ZONE_TOKEN_ENV).strip_edges()


## `transport` defaults to a real `WebSocketPeer`; tests inject a fake carrying
## the same contract. A transport that does not satisfy it puts the connection
## straight into `FAILED` — loudly, at the point of the mistake.
func _init(transport: Object = null) -> void:
	_transport = transport if transport != null else WebSocketPeer.new()
	_store = ReplicaStore.new()
	var missing := _missing_transport_methods(_transport)
	if not missing.is_empty():
		_enter_failed(ERR_TRANSPORT, "transport is missing %s" % ", ".join(missing))


## Open a connection to `url`. Returns false and records an error class when
## refused. Legal from DISCONNECTED, CLOSED and FAILED; a reconnect discards
## the previous table, because the new stream carries its own base snapshot.
##
## Not legal while the transport is busy — connected, or still finishing a
## close handshake. Both are refused under `ERR_STATE`; from `CLOSING`, poll()
## until the state reaches `CLOSED` and then reconnect.
func connect_to(url: String, entity_kinds := false) -> bool:
	if _state == State.FAILED and _error == ERR_TRANSPORT:
		return false  # an unusable transport cannot be retried into working

	# Busy-transport checks come FIRST, before any check on the argument. A
	# malformed url handed in while the socket is live must not leave that
	# socket open and unreferenced: the server would hold its observer and
	# buffer for us until it times out.
	#
	# Neither refusal is a FAILURE: nothing has broken, the transport is simply
	# not free yet, so neither enters FAILED. Turning an ordinary "too early"
	# into a terminal state would also overwrite the real error class of a
	# connection that had already failed.
	#
	# They differ in what they do about the socket, and deliberately so. A LIVE
	# or CONNECTING socket is hung up here and the lifecycle follows it to
	# CLOSING/CLOSED — leaving it open and unreferenced would strand the
	# server holding an observer and buffering for a client that has moved on.
	# A socket that is merely still CLOSING has no such problem: the handshake
	# is already in flight, so that branch leaves the lifecycle untouched and
	# lets poll() finish it.
	if _state == State.CONNECTING or _state == State.LIVE:
		_close_transport()
		_state = State.CLOSING if _transport_closing else State.CLOSED
		_refuse_busy("already connected — the socket has been hung up; poll() until CLOSED, then reconnect")
		return false
	if _transport_closing:
		_refuse_busy("close handshake still in flight — poll() until CLOSED before reconnecting")
		return false

	var target := url.strip_edges()
	if target.is_empty():
		_enter_failed(ERR_URL, "no zone url")
		return false
	if not target.begins_with(URL_SCHEME):
		# Deliberately does NOT echo the url: it may carry userinfo.
		_enter_failed(ERR_SCHEME, "zone url must use %s — the transport ADR settles TLS" % URL_SCHEME)
		return false
	var tls_options: TLSOptions = null
	var tls_name := OS.get_environment(ZONE_TLS_SERVER_NAME_ENV)
	if not tls_name.is_empty():
		if not _valid_tls_server_name(tls_name) or not _valid_loopback_target(target):
			_enter_failed(ERR_TLS, "explicit TLS identity requires a canonical loopback zone URL and a valid DNS name")
			return false
		# Verified client options retain the system CA chain. The tunnel changes
		# only which DNS identity the peer must prove, never whether it proves it.
		tls_options = TLSOptions.client(null, tls_name)
	var token := zone_token()
	if token.is_empty():
		_enter_failed(ERR_TOKEN, "no allocation token — set %s (zone admission answers 401 without it)" % ZONE_TOKEN_ENV)
		return false
	_wire_version = WireCodec.VERSION
	_movement = null
	if OS.get_environment("WAR_ZONE_MOVEMENT") == "1":
		_wire_version = WireCodec.ENTITY_KIND_VERSION if entity_kinds else WireCodec.MOVEMENT_VERSION
		for method: String in MOVEMENT_TRANSPORT_METHODS:
			if not _transport.has_method(method):
				_enter_failed(ERR_MOVEMENT_TRANSPORT, "movement transport is missing %s" % method)
				return false
		_movement = ZoneMovement.new(_wire_version)
		_transport.call("set_outbound_buffer_size", ZoneMovement.MAX_OUTBOUND_BYTES)
	elif entity_kinds:
		_enter_failed(WireCodec.ERR_VERSION, "entity kinds require WAR_ZONE_MOVEMENT=1")
		return false

	_store = ReplicaStore.new()
	_error = ""
	_error_detail = ""
	_frames_applied = 0

	# Admission runs before the upgrade, so the credential has to ride along
	# with the handshake itself; there is no post-connect place to present it.
	_transport.call("set_handshake_headers", PackedStringArray([
		"Authorization: Bearer %s" % token,
		"%s: %d" % [WIRE_VERSION_HEADER, _wire_version],
	]))

	# Both of these have to be set BEFORE the connection is opened: they size
	# the peer's buffers for the socket it is about to create. A frame the
	# decoder would accept must be receivable, or the transport silently
	# becomes a second, stricter and undocumented limit on the wire contract.
	_transport.call("set_inbound_buffer_size", MAX_FRAME_BYTES)

	var result: int
	if tls_options == null:
		result = _transport.call("connect_to_url", target)
	else:
		result = _transport.call("connect_to_url", target, tls_options)
	if result != OK:
		_enter_failed(ERR_OPEN, "transport refused the zone url (error %d)" % result)
		return false
	_state = State.CONNECTING
	return true


## The override is deliberately narrower than an ordinary WebSocket URL. No
## userinfo, escaped authority, proxy-shaped query, fragment or backslash may
## turn an apparently local URL into a different destination.
static func _valid_loopback_target(target: String) -> bool:
	for forbidden: String in ["@", "%", "?", "#", "\\"]:
		if target.contains(forbidden):
			return false
	for index: int in range(target.length()):
		if target.unicode_at(index) <= 32 or target.unicode_at(index) == 127:
			return false
	var remainder := target.substr(URL_SCHEME.length())
	var slash := remainder.find("/")
	var authority := remainder if slash < 0 else remainder.substr(0, slash)
	if authority.begins_with("["):
		var closing := authority.find("]")
		if closing < 0 or not _ipv6_loopback(authority.substr(1, closing - 1)):
			return false
		var suffix := authority.substr(closing + 1)
		return suffix.is_empty() or (suffix.begins_with(":") and _valid_tunnel_port(suffix.substr(1)))
	var parts := authority.split(":")
	if parts.is_empty() or parts.size() > 2:
		return false
	if parts[0].to_lower() != "localhost" and not _ipv4_loopback(parts[0]):
		return false
	return parts.size() == 1 or _valid_tunnel_port(parts[1])


static func _valid_tunnel_port(port: String) -> bool:
	if port.is_empty() or port.length() > 5:
		return false
	for index: int in range(port.length()):
		if port.unicode_at(index) < 48 or port.unicode_at(index) > 57:
			return false
	return port.to_int() > 0 and port.to_int() <= 65535


static func _ipv4_loopback(host: String) -> bool:
	var octets := host.split(".")
	if octets.size() != 4 or octets[0] != "127":
		return false
	for octet: String in octets:
		if octet.is_empty() or octet.length() > 3 or not octet.is_valid_int():
			return false
		var value := octet.to_int()
		if value < 0 or value > 255 or octet != str(value):
			return false
	return true


static func _ipv6_loopback(host: String) -> bool:
	# Validate the address before inspecting its spelling: only a final 16-bit
	# group equal to one with every preceding group zero denotes IPv6 loopback.
	return host.is_valid_ip_address() and host.contains(":") and host.ends_with("1") and host.replace(":", "").replace("0", "") == "1"


static func _valid_tls_server_name(name: String) -> bool:
	if name.length() > 253 or name.is_valid_ip_address():
		return false
	var labels := name.split(".")
	if labels.size() < 2 or labels[-1].is_valid_int():
		return false
	for label: String in labels:
		if label.is_empty() or label.length() > 63 or label.begins_with("-") or label.ends_with("-"):
			return false
		for index: int in range(label.length()):
			var code := label.unicode_at(index)
			var valid := (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or code == 45
			if not valid:
				return false
	return true


## Advance the connection: pump the transport, track its ready state, and fold
## every frame it has delivered. Safe and cheap to call every frame; a no-op
## unless the connection is CONNECTING, LIVE or pumping a close handshake.
func poll(now_usec: int = -1) -> void:
	# A transport we have closed still owes us a close handshake, and it only
	# makes progress while it is polled. This runs whatever the wrapper state
	# is — a FAILED connection's socket has to finish closing too — and never
	# folds, because frames arriving after we asked to close are not ours to
	# apply.
	if _transport_closing:
		_transport.call("poll")
		if int(_transport.call("get_ready_state")) == WebSocketPeer.STATE_CLOSED:
			_transport_closing = false
			if _state == State.CLOSING:
				_state = State.CLOSED
		return
	if _state != State.CONNECTING and _state != State.LIVE:
		return
	_transport.call("poll")
	var ready: int = _transport.call("get_ready_state")
	match ready:
		WebSocketPeer.STATE_CONNECTING:
			_state = State.CONNECTING
		WebSocketPeer.STATE_OPEN:
			_state = State.LIVE
			_drain()
			if _state == State.LIVE and _movement != null and _store.has_base():
				var refused := _movement.pump(_transport, Time.get_ticks_usec() if now_usec < 0 else now_usec)
				if not refused.is_empty():
					_fail_stream(refused, "movement")
		WebSocketPeer.STATE_CLOSING:
			# Draining here would fold frames sent after the peer began
			# closing; the close handshake is not a delivery guarantee.
			if _state == State.LIVE:
				_movement = null
				_state = State.CLOSING
				_transport_closing = true
		_:
			# The peer is closed, but what that MEANS depends on whether it
			# ever opened. From LIVE it is an ordinary hang-up. From
			# CONNECTING the handshake was refused and the socket never
			# carried a frame — admission answering 401 to a stale token
			# looks exactly like this — so recording a clean close would
			# leave the opt-in silently offline and indistinguishable from a
			# deliberate stop.
			if _state == State.CONNECTING:
				# WebSocketPeer hides HTTP refusal details. A version refusal,
				# failed admission and an unreachable zone look alike here.
				_enter_failed(ERR_HANDSHAKE, "zone handshake failed. Check connectivity, admission and support for wire v%d" % _wire_version)
			else:
				_movement = null
				_state = State.CLOSED


## Close the connection. Idempotent, and never turns a FAILED connection into
## a clean CLOSED one — the failure is what the caller needs to see.
##
## Closing a live socket usually lands in `CLOSING`, not `CLOSED`: the peer's
## close handshake completes under `poll()`. But a peer whose connection is
## already gone — hung up by the server, or closed while still CONNECTING —
## reports `STATE_CLOSED` the moment it is asked to close, and then there is
## no handshake left to wait for. Reading the outcome from the transport
## instead of assuming one keeps `CLOSING` honest: it means "still hanging
## up", so nothing can sit in it with no handshake in flight to leave it.
func close() -> void:
	if _state == State.FAILED:
		return
	if _state == State.CONNECTING or _state == State.LIVE:
		_close_transport()
		_state = State.CLOSING if _transport_closing else State.CLOSED
		return
	if _state == State.CLOSING:
		return  # idempotent; the handshake is already in flight
	_state = State.CLOSED


## Current lifecycle state.
func state() -> State:
	return _state


## Whether frames are currently being consumed.
func is_live() -> bool:
	return _state == State.LIVE


## The error class of a failure, or "" when there has been none. One of this
## class's `ERR_*`, or the `WireCodec`/`ReplicaStore` class that refused.
func error() -> String:
	return _error


## Human-readable detail for the recorded error class.
func error_detail() -> String:
	return _error_detail


## Number of frames folded into the table since the current connection began.
func frames_applied() -> int:
	return _frames_applied


## The replicated entity table. Read-only from a caller's point of view: it is
## only ever mutated by this class's fold.
func store() -> ReplicaStore:
	return _store


## A producer submits finite planar direction when it has fresh input. The
## player's controls produce it only under WAR_PREDICTED_MOVEMENT (#812);
## silence lets the server stop.
func queue_movement(direction: Vector2, sprint: bool = false) -> bool:
	if _state != State.LIVE or _movement == null or not _store.has_base():
		return false
	return _movement.queue(direction, sprint)


func movement_state() -> Dictionary:
	return {} if _movement == null else _movement.own_state()


func pending_movement_count() -> int:
	return 0 if _movement == null else _movement.pending_count()


## Samples the transport accepted since the last call. Empty without movement.
func take_sent_movement() -> Array[Dictionary]:
	if _movement == null:
		return []
	return _movement.take_sent()


## Fold every frame the transport has already delivered, stopping at the first
## refusal. Draining the whole queue keeps a slow frame from accumulating
## latency across polls.
func _drain() -> void:
	while true:
		var available: int = _transport.call("get_available_packet_count")
		if available <= 0:
			return
		var bytes: PackedByteArray = _transport.call("get_packet")
		# The ADR settles one codec payload per BINARY message. A text message
		# is a server or proxy protocol violation, and it must not be laundered
		# into state just because its bytes happen to parse — the control and
		# NUL bytes of a small snapshot are valid UTF-8, so a text frame can
		# decode perfectly well. Refusing it keeps the violation visible.
		if _transport.call("was_string_packet"):
			_fail_stream({"error": ERR_TEXT, "detail": "TEXT message; the wire contract is binary-only"}, "transport")
			return
		var decoded := WireCodec.decode_movement_frame(bytes, _wire_version) if _movement != null else WireCodec.decode(bytes)
		if decoded.get("ok") != true:
			_fail_stream(decoded, "decode")
			return
		if _movement != null and decoded["kind"] == WireCodec.KIND_MOVEMENT_ACK:
			if not _store.has_base():
				_fail_stream({"error": "movement_join", "detail": "own ACK preceded join snapshot"}, "movement")
				return
			var refused := _movement.acknowledge(decoded["ack"])
			if not refused.is_empty():
				_fail_stream(refused, "movement")
				return
			continue
		var applied: Dictionary = _store.apply(decoded)
		if applied.get("ok") != true:
			_fail_stream(applied, "fold")
			return
		_frames_applied += 1


## Record a refusal under its own error class and close the socket. The table
## keeps whatever it held before the refused frame.
func _fail_stream(refusal: Dictionary, stage: String) -> void:
	var error_class: String = str(refusal.get("error", "unknown"))
	var detail: String = str(refusal.get("detail", ""))
	_close_transport()
	_enter_failed(error_class, "%s refused frame %d: %s" % [stage, _frames_applied, detail])


## Ask the transport to close and remember that its handshake is outstanding.
## Every path that closes the socket goes through here, so none of them can
## forget to keep polling it.
func _close_transport() -> void:
	_movement = null
	_transport.call("close")
	_transport_closing = int(_transport.call("get_ready_state")) != WebSocketPeer.STATE_CLOSED


## Record a "the transport is not free yet" refusal without touching the
## lifecycle. A connection that has already FAILED keeps its own error class:
## what diverged is far more useful to the caller than the fact that a
## reconnect was attempted a poll too early.
func _refuse_busy(detail: String) -> void:
	if _state == State.FAILED:
		return
	_error = ERR_STATE
	_error_detail = detail


func _enter_failed(error_class: String, detail: String) -> void:
	_movement = null
	_state = State.FAILED
	_error = error_class
	_error_detail = detail


func _missing_transport_methods(transport: Object) -> Array[String]:
	var missing: Array[String] = []
	for method: String in REQUIRED_TRANSPORT_METHODS:
		if not transport.has_method(method):
			missing.append(method)
	return missing
