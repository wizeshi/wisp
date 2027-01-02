// Copyright © 2026 wizeshi
// Spotify Connect handoff cartridge matching Desktop 1.3.14.3042 wire.proto.
// Note: flutter_js QuickJS does NOT support BigInt literals or BigInt() calls.
// All varint and GID arithmetic uses pure IEEE-754 safe-integer / byte-array math.

var CONNECT_BASE = 'https://spclient.wg.spotify.com/connect-state/v1';
var DEALER_BASE = 'wss://dealer.g2.spotify.com:443/';
var SPOTIFY_DESKTOP_VERSION = '1.3.14.3042';
var SPOTIFY_USER_AGENT = 'Spotify/' + SPOTIFY_DESKTOP_VERSION;
var SPOTIFY_CLIENT_ID = '65b708073fc0480ea92a077233ca87bd';
var SPOTIFY_DJ_PLAYLIST_ID = '37i9dQZF1EYkqdzj48dyYq';
var BASE62_ALPHABET = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

var DEVICE_TYPE_NAMES = {
  0: 'unknown',
  1: 'computer',
  2: 'tablet',
  3: 'smartphone',
  4: 'speaker',
  5: 'tv',
  6: 'avr',
  7: 'stb',
  8: 'audio_dongle',
  9: 'game_console',
  10: 'cast_video',
  11: 'cast_audio',
  12: 'automobile',
  13: 'smartwatch',
  14: 'chromebook',
  100: 'unknown',
  101: 'speaker',
  102: 'unknown',
  103: 'speaker'
};

var PUT_STATE_REASON = {
  NEW_CONNECTION: 9,
  PLAYER_STATE_CHANGED: 4,
  VOLUME_CHANGED: 5,
  BECAME_INACTIVE: 7
};

var MEMBER_TYPE_CONNECT_STATE = 2;
var DEVICE_TYPE_COMPUTER = 1;
var DEVICE_TYPE_TABLET = 2;
var DEVICE_TYPE_SMARTPHONE = 3;

var HEARTBEAT_INTERVAL_MS = 15000;
var HEARTBEAT_TIMEOUT_MS = 10000;
var MIN_RECONNECT_MS = 1000;
var MAX_RECONNECT_MS = 15000;
var RATE_LIMIT_RECONNECT_MS = 120000;

// ---------------------------------------------------------------------------
// Runtime state
// ---------------------------------------------------------------------------
var _running = false;
var _wsId = -1;
var _connectionId = '';
var _localDeviceId = '';
var _localDeviceName = 'wisp';
var _hostDeviceNameSet = false;
var _localDeviceType = DEVICE_TYPE_COMPUTER;
var _localDeviceModel = 'PC desktop';
var _localUsername = '';
var _messageId = 1;
var _lastCommandSender = '';
var _lastCommandMessageId = 0;
var _lastRequestKey = '';
var _isLocalActive = false;
var _sessionId = '';
var _playbackId = '';
var _queueRevision = '';
var _lastTrackUri = '';
var _lastContextUri = '';
var _lastQueueKey = '';
var _startedPlayingAt = 0;
var _hasBeenPlayingForMs = 0;
var _lastPublishAtMs = 0;
var _lastWasPlaying = false;
var _lastVolumeRaw = 32768;
var _lastClusterTimestamp = 0;
var _latestCluster = null;
var _reconnectDelayMs = MIN_RECONNECT_MS;
var _heartbeatTimer = null;
var _pongTimer = null;
var _reconnectTimer = null;
var _connectEpoch = 0;

// ---------------------------------------------------------------------------
// UTF-8 & Base64 helpers (no TextEncoder/TextDecoder assumptions)
// ---------------------------------------------------------------------------
function utf8Encode(str) {
  var s = String(str === undefined || str === null ? '' : str);
  var out = [];
  for (var i = 0; i < s.length; i++) {
    var code = s.charCodeAt(i);
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < s.length) {
      var next = s.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        var cp = ((code - 0xd800) << 10) + (next - 0xdc00) + 0x10000;
        out.push(
          0xf0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3f),
          0x80 | ((cp >> 6) & 0x3f),
          0x80 | (cp & 0x3f)
        );
        i++;
      } else {
        out.push(0xef, 0xbf, 0xbd);
      }
    } else if (code >= 0xd800 && code <= 0xdfff) {
      out.push(0xef, 0xbf, 0xbd);
    } else {
      out.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    }
  }
  return new Uint8Array(out);
}

function utf8Decode(bytes, start, end) {
  var i = start || 0;
  var limit = end !== undefined ? end : bytes.length;
  var chars = [];
  while (i < limit) {
    var b1 = bytes[i++];
    if (b1 < 0x80) {
      chars.push(b1);
    } else if ((b1 & 0xe0) === 0xc0 && i < limit) {
      var b2 = bytes[i++];
      chars.push(((b1 & 0x1f) << 6) | (b2 & 0x3f));
    } else if ((b1 & 0xf0) === 0xe0 && i + 1 < limit) {
      var c2 = bytes[i++];
      var c3 = bytes[i++];
      chars.push(((b1 & 0x0f) << 12) | ((c2 & 0x3f) << 6) | (c3 & 0x3f));
    } else if ((b1 & 0xf8) === 0xf0 && i + 2 < limit) {
      var d2 = bytes[i++];
      var d3 = bytes[i++];
      var d4 = bytes[i++];
      var cp = ((b1 & 0x07) << 18) | ((d2 & 0x3f) << 12) | ((d3 & 0x3f) << 6) | (d4 & 0x3f);
      cp -= 0x10000;
      chars.push(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
    } else {
      chars.push(0xfffd);
    }
  }
  var out = '';
  for (var j = 0; j < chars.length; j += 1024) {
    out += String.fromCharCode.apply(null, chars.slice(j, j + 1024));
  }
  return out;
}

function bytesToBase64(bytes) {
  if (!bytes || bytes.length === 0) return '';
  var parts = [];
  for (var i = 0; i < bytes.length; i += 4096) {
    var end = i + 4096 < bytes.length ? i + 4096 : bytes.length;
    parts.push(String.fromCharCode.apply(null, bytes.subarray(i, end)));
  }
  return btoa(parts.join(''));
}

function base64ToBytes(b64) {
  if (!b64) return new Uint8Array(0);
  var raw = atob(String(b64));
  var out = new Uint8Array(raw.length);
  for (var i = 0; i < raw.length; i++) {
    out[i] = raw.charCodeAt(i) & 0xff;
  }
  return out;
}

function isGzipBytes(bytes) {
  return bytes && bytes.length >= 2 && bytes[0] === 0x1f && bytes[1] === 0x8b;
}

async function decodeDealerPayload(b64) {
  if (!b64 || typeof b64 !== 'string') return null;
  var bytes = base64ToBytes(b64);
  if (isGzipBytes(bytes)) {
    return await wisp.crypto.gunzip(bytes);
  }
  return bytes;
}

// ---------------------------------------------------------------------------
// 16-byte big-endian GID -> 22-char base62 Spotify URI (zero BigInt)
// ---------------------------------------------------------------------------
function gidToBase62Uri(bytes) {
  if (!bytes || bytes.length !== 16) return '';
  var num = [];
  for (var i = 0; i < 16; i++) num.push(bytes[i] & 0xff);
  var digits = new Array(22);
  for (var pos = 21; pos >= 0; pos--) {
    var rem = 0;
    for (var j = 0; j < 16; j++) {
      var cur = rem * 256 + num[j];
      num[j] = Math.floor(cur / 62);
      rem = cur % 62;
    }
    digits[pos] = BASE62_ALPHABET.charAt(rem);
  }
  return 'spotify:track:' + digits.join('');
}

function generateUuid() {
  var hex = '0123456789abcdef';
  var parts = [8, 4, 4, 4, 12];
  var out = [];
  for (var p = 0; p < parts.length; p++) {
    var seg = '';
    for (var i = 0; i < parts[p]; i++) {
      seg += hex.charAt(Math.floor(Math.random() * 16));
    }
    out.push(seg);
  }
  return out.join('-');
}

function generateHexId(len) {
  var hex = '0123456789abcdef';
  var out = '';
  for (var i = 0; i < len; i++) {
    out += hex.charAt(Math.floor(Math.random() * 16));
  }
  return out;
}

function isValidSpotifyItemUri(uri) {
  if (!uri || typeof uri !== 'string') return false;
  var idx = uri.lastIndexOf(':');
  if (idx < 0) return false;
  var prefix = uri.slice(0, idx);
  var id = uri.slice(idx + 1);
  if (prefix !== 'spotify:track' && prefix !== 'spotify:episode') return false;
  return id.length === 22 && /^[A-Za-z0-9]+$/.test(id);
}

function formatSpotifyTrackUri(trackOrId, source) {
  if (!trackOrId) return '';
  if (typeof trackOrId === 'object') {
    if (trackOrId.uri && isValidSpotifyItemUri(trackOrId.uri)) {
      return trackOrId.uri;
    }
    var objId = trackOrId.id ? String(trackOrId.id).trim() : '';
    var objSrc = trackOrId.source ? String(trackOrId.source).trim().toLowerCase() : '';
    return formatSpotifyTrackUri(objId, objSrc);
  }
  var id = String(trackOrId).trim();
  if (!id) return '';
  if (isValidSpotifyItemUri(id)) return id;
  var src = source ? String(source).trim().toLowerCase() : '';
  if (!src || src === 'spotify') {
    return 'spotify:track:' + id;
  }
  return '';
}

function expandSpotifyCollectionUri(uri) {
  if (uri === 'spotify:collection' && _localUsername) {
    return 'spotify:user:' + _localUsername + ':collection';
  }
  return uri;
}

function formatSpotifyContextUri(state) {
  if (!state) return '';
  var ctxSource = state.contextSource ? String(state.contextSource).trim().toLowerCase() : '';
  var ctxType = state.contextType ? String(state.contextType).trim().toLowerCase() : '';
  var ctxId = state.contextId ? String(state.contextId).trim() : '';
  if (ctxType || ctxId) {
    if (ctxSource && ctxSource !== 'spotify') return '';
    if (ctxId.indexOf('spotify:') === 0 && ctxId.indexOf('spotify:local') !== 0 && ctxId.indexOf('PlaybackContextType.') < 0) {
      return expandSpotifyCollectionUri(ctxId);
    }
    if (ctxType === 'liked_songs') {
      return _localUsername ? ('spotify:user:' + _localUsername + ':collection') : 'spotify:collection';
    }
    if (ctxType === 'playlist') {
      return ctxId ? ('spotify:playlist:' + ctxId) : '';
    }
    if (ctxType === 'album') {
      return ctxId ? ('spotify:album:' + ctxId) : '';
    }
    if (ctxType === 'artist') {
      return ctxId ? ('spotify:artist:' + ctxId) : '';
    }
    if (ctxType === 'dj') {
      return 'spotify:playlist:' + (ctxId || SPOTIFY_DJ_PLAYLIST_ID);
    }
  }
  var rawCtx = state.contextUri ? String(state.contextUri).trim() : '';
  rawCtx = expandSpotifyCollectionUri(rawCtx);
  if (rawCtx && rawCtx.indexOf('spotify:') === 0 && rawCtx.indexOf('spotify:local') !== 0 && rawCtx.indexOf('PlaybackContextType.') < 0) {
    return rawCtx;
  }
  return '';
}

function parseSpotifyContextUri(uri) {
  if (!uri || typeof uri !== 'string') return null;
  var trimmed = uri.trim();
  if (!trimmed) return null;
  var lower = trimmed.toLowerCase();
  if (lower === 'spotify:collection' || (lower.indexOf('spotify:user:') === 0 && lower.indexOf(':collection') === lower.length - ':collection'.length)) {
    return {
      contextType: 'liked_songs',
      contextId: 'liked_songs',
      contextSource: 'spotify',
      contextName: 'Liked Songs'
    };
  }
  if (trimmed.indexOf(SPOTIFY_DJ_PLAYLIST_ID) >= 0) {
    return {
      contextType: 'dj',
      contextId: SPOTIFY_DJ_PLAYLIST_ID,
      contextSource: 'spotify',
      contextName: 'Spotify DJ'
    };
  }
  var parts = trimmed.split(':');
  if (parts.length >= 3 && parts[0].toLowerCase() === 'spotify') {
    var kind = parts[parts.length - 2].toLowerCase();
    var id = parts[parts.length - 1];
    if (id && (kind === 'playlist' || kind === 'album' || kind === 'artist')) {
      return {
        contextType: kind,
        contextId: id,
        contextSource: 'spotify'
      };
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Minimal IEEE-754 safe-integer Protobuf Writer
// ---------------------------------------------------------------------------
function ProtoWriter() {
  this.buf = [];
}

ProtoWriter.prototype.writeByte = function (b) {
  this.buf.push(b & 0xff);
};

ProtoWriter.prototype.writeBytesRaw = function (bytes) {
  for (var i = 0; i < bytes.length; i++) {
    this.buf.push(bytes[i] & 0xff);
  }
};

ProtoWriter.prototype.writeVarint = function (value) {
  var v = Math.floor(Number(value) || 0);
  if (v < 0) v = 0;
  if (v === 0) {
    this.buf.push(0);
    return;
  }
  while (v >= 128) {
    var low = v % 128;
    this.buf.push((low | 0x80) & 0xff);
    v = Math.floor(v / 128);
  }
  this.buf.push(v & 0x7f);
};

ProtoWriter.prototype.writeTag = function (fieldNum, wireType) {
  this.writeVarint(fieldNum * 8 + wireType);
};

ProtoWriter.prototype.writeBool = function (fieldNum, val) {
  if (!val) return;
  this.writeTag(fieldNum, 0);
  this.buf.push(1);
};

ProtoWriter.prototype.writeUint = function (fieldNum, val) {
  var v = Math.floor(Number(val) || 0);
  if (v === 0) return;
  this.writeTag(fieldNum, 0);
  this.writeVarint(v);
};

ProtoWriter.prototype.writeEnum = function (fieldNum, val) {
  this.writeUint(fieldNum, val);
};

ProtoWriter.prototype.writeDouble = function (fieldNum, val) {
  var num = Number(val) || 0;
  if (num === 0) return;
  this.writeTag(fieldNum, 1);
  var ab = new ArrayBuffer(8);
  var dv = new DataView(ab);
  dv.setFloat64(0, num, true);
  var view = new Uint8Array(ab);
  this.writeBytesRaw(view);
};

ProtoWriter.prototype.writeBytes = function (fieldNum, bytes) {
  if (!bytes || bytes.length === 0) return;
  this.writeTag(fieldNum, 2);
  this.writeVarint(bytes.length);
  this.writeBytesRaw(bytes);
};

ProtoWriter.prototype.writeString = function (fieldNum, str) {
  if (str === undefined || str === null || str === '') return;
  var encoded = utf8Encode(String(str));
  if (encoded.length === 0) return;
  this.writeBytes(fieldNum, encoded);
};

ProtoWriter.prototype.writeMessage = function (fieldNum, writer) {
  if (!writer) return;
  var bytes = writer.toBytes();
  if (bytes.length === 0) return;
  this.writeBytes(fieldNum, bytes);
};

ProtoWriter.prototype.writeMapEntry = function (fieldNum, key, value) {
  var entry = new ProtoWriter();
  entry.writeString(1, key);
  entry.writeString(2, value);
  this.writeBytes(fieldNum, entry.toBytes());
};

ProtoWriter.prototype.toBytes = function () {
  return new Uint8Array(this.buf);
};

// ---------------------------------------------------------------------------
// Minimal IEEE-754 safe-integer Protobuf Reader
// ---------------------------------------------------------------------------
function ProtoReader(bytes, start, end) {
  this.bytes = bytes;
  this.pos = start || 0;
  this.end = end !== undefined ? end : bytes.length;
}

ProtoReader.prototype.eof = function () {
  return this.pos >= this.end;
};

ProtoReader.prototype.readVarint = function () {
  var result = 0;
  var multiplier = 1;
  for (var i = 0; i < 10; i++) {
    if (this.pos >= this.end) break;
    var b = this.bytes[this.pos++];
    if (i < 7) {
      result += (b & 0x7f) * multiplier;
      multiplier *= 128;
    } else if (i === 7 && (b & 0x7f) <= 15) {
      result += (b & 0x7f) * multiplier;
    }
    if ((b & 0x80) === 0) break;
  }
  return result;
};

ProtoReader.prototype.readTag = function () {
  if (this.pos >= this.end) return null;
  var tag = this.readVarint();
  return { field: Math.floor(tag / 8), wire: tag % 8 };
};

ProtoReader.prototype.readBytes = function () {
  var len = this.readVarint();
  var start = this.pos;
  var end = Math.min(this.end, start + len);
  this.pos = end;
  return this.bytes.subarray(start, end);
};

ProtoReader.prototype.readString = function () {
  var b = this.readBytes();
  return utf8Decode(b, 0, b.length);
};

ProtoReader.prototype.readDouble = function () {
  if (this.pos + 8 > this.end) {
    this.pos = this.end;
    return 0;
  }
  var ab = new ArrayBuffer(8);
  var view = new Uint8Array(ab);
  for (var i = 0; i < 8; i++) view[i] = this.bytes[this.pos + i];
  this.pos += 8;
  return new DataView(ab).getFloat64(0, true);
};

ProtoReader.prototype.skip = function (wireType) {
  if (wireType === 0) {
    this.readVarint();
  } else if (wireType === 1) {
    this.pos = Math.min(this.end, this.pos + 8);
  } else if (wireType === 2) {
    var len = this.readVarint();
    this.pos = Math.min(this.end, this.pos + len);
  } else if (wireType === 5) {
    this.pos = Math.min(this.end, this.pos + 4);
  } else {
    this.pos = this.end;
  }
};

// ---------------------------------------------------------------------------
// Protobuf decoders matching wire.proto
// ---------------------------------------------------------------------------
function decodeMapStringEntry(bytes) {
  var r = new ProtoReader(bytes);
  var key = '';
  var value = '';
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 2) key = r.readString();
    else if (t.field === 2 && t.wire === 2) value = r.readString();
    else r.skip(t.wire);
  }
  return { key: key, value: value };
}

function decodeDeviceAlias(bytes) {
  var r = new ProtoReader(bytes);
  var alias = { id: 0, displayName: '', isGroup: false };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 0) alias.id = r.readVarint();
    else if (t.field === 2 && t.wire === 2) alias.displayName = r.readString();
    else if (t.field === 3 && t.wire === 0) alias.isGroup = r.readVarint() !== 0;
    else r.skip(t.wire);
  }
  return alias;
}

function decodeCapabilities(bytes) {
  var r = new ProtoReader(bytes);
  var caps = {
    disableVolume: false,
    connectDisabled: false,
    isControllable: false
  };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 13 && t.wire === 0) caps.disableVolume = r.readVarint() !== 0;
    else if (t.field === 14 && t.wire === 0) caps.connectDisabled = r.readVarint() !== 0;
    else if (t.field === 16 && t.wire === 0) caps.isControllable = r.readVarint() !== 0;
    else r.skip(t.wire);
  }
  return caps;
}

// Rustify's shown_name priority:
// (a.id !== selected_alias_id, a.is_group, a.id) -> display_name, fallback name, fallback 'Device'
function pickShownName(info) {
  var aliases = info.deviceAliases || [];
  var best = null;
  for (var i = 0; i < aliases.length; i++) {
    var a = aliases[i];
    if (!a.displayName || !a.displayName.trim()) continue;
    var notSelected = a.id !== info.selectedAliasId ? 1 : 0;
    var isGroup = a.isGroup ? 1 : 0;
    if (!best) {
      best = { a: a, k0: notSelected, k1: isGroup, k2: a.id };
    } else if (
      notSelected < best.k0 ||
      (notSelected === best.k0 && isGroup < best.k1) ||
      (notSelected === best.k0 && isGroup === best.k1 && a.id < best.k2)
    ) {
      best = { a: a, k0: notSelected, k1: isGroup, k2: a.id };
    }
  }
  if (best) return best.a.displayName;
  if (info.name && info.name.length > 0) return info.name;
  return 'Device';
}

function decodeDeviceInfo(bytes) {
  var r = new ProtoReader(bytes);
  var info = {
    canPlay: false,
    volume: 0,
    name: '',
    capabilities: { disableVolume: false, connectDisabled: false, isControllable: false },
    deviceType: 0,
    deviceId: '',
    brand: '',
    model: '',
    selectedAliasId: 0,
    deviceAliases: [],
    isOffline: false,
    isGroup: false
  };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 0) info.canPlay = r.readVarint() !== 0;
    else if (t.field === 2 && t.wire === 0) info.volume = r.readVarint();
    else if (t.field === 3 && t.wire === 2) info.name = r.readString();
    else if (t.field === 4 && t.wire === 2) info.capabilities = decodeCapabilities(r.readBytes());
    else if (t.field === 7 && t.wire === 0) info.deviceType = r.readVarint();
    else if (t.field === 10 && t.wire === 2) info.deviceId = r.readString();
    else if (t.field === 14 && t.wire === 2) info.brand = r.readString();
    else if (t.field === 15 && t.wire === 2) info.model = r.readString();
    else if (t.field === 19 && t.wire === 0) info.selectedAliasId = r.readVarint();
    else if (t.field === 20 && t.wire === 2) {
      var aliasEntry = new ProtoReader(r.readBytes());
      var aliasBytes = null;
      while (!aliasEntry.eof()) {
        var at = aliasEntry.readTag();
        if (!at) break;
        if (at.field === 2 && at.wire === 2) aliasBytes = aliasEntry.readBytes();
        else aliasEntry.skip(at.wire);
      }
      if (aliasBytes) info.deviceAliases.push(decodeDeviceAlias(aliasBytes));
    } else if (t.field === 21 && t.wire === 0) info.isOffline = r.readVarint() !== 0;
    else if (t.field === 25 && t.wire === 0) info.isGroup = r.readVarint() !== 0;
    else r.skip(t.wire);
  }
  return info;
}

function decodeProvidedTrack(bytes) {
  var r = new ProtoReader(bytes);
  var tr = { uri: '', uid: '', metadata: {}, provider: '', albumUri: '', artistUri: '' };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 2) tr.uri = r.readString();
    else if (t.field === 2 && t.wire === 2) tr.uid = r.readString();
    else if (t.field === 3 && t.wire === 2) {
      var kv = decodeMapStringEntry(r.readBytes());
      if (kv.key) tr.metadata[kv.key] = kv.value;
    } else if (t.field === 6 && t.wire === 2) tr.provider = r.readString();
    else if (t.field === 8 && t.wire === 2) tr.albumUri = r.readString();
    else if (t.field === 10 && t.wire === 2) tr.artistUri = r.readString();
    else r.skip(t.wire);
  }
  return tr;
}

function decodePlayerOptions(bytes) {
  var r = new ProtoReader(bytes);
  var opts = { shufflingContext: false, repeatingContext: false, repeatingTrack: false };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 0) opts.shufflingContext = r.readVarint() !== 0;
    else if (t.field === 2 && t.wire === 0) opts.repeatingContext = r.readVarint() !== 0;
    else if (t.field === 3 && t.wire === 0) opts.repeatingTrack = r.readVarint() !== 0;
    else r.skip(t.wire);
  }
  return opts;
}

function decodeRemoteState(bytes) {
  var r = new ProtoReader(bytes);
  var st = {
    timestamp: 0,
    contextUri: '',
    track: null,
    playbackSpeed: 1,
    positionAsOfTimestamp: 0,
    duration: 0,
    isPlaying: false,
    isPaused: false,
    isBuffering: false,
    options: { shufflingContext: false, repeatingContext: false, repeatingTrack: false },
    nextTracks: [],
    contextMetadata: {},
    pageMetadata: {}
  };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 0) st.timestamp = r.readVarint();
    else if (t.field === 2 && t.wire === 2) st.contextUri = r.readString();
    else if (t.field === 7 && t.wire === 2) st.track = decodeProvidedTrack(r.readBytes());
    else if (t.field === 9 && t.wire === 1) st.playbackSpeed = r.readDouble() || 1;
    else if (t.field === 10 && t.wire === 0) st.positionAsOfTimestamp = r.readVarint();
    else if (t.field === 11 && t.wire === 0) st.duration = r.readVarint();
    else if (t.field === 12 && t.wire === 0) st.isPlaying = r.readVarint() !== 0;
    else if (t.field === 13 && t.wire === 0) st.isPaused = r.readVarint() !== 0;
    else if (t.field === 14 && t.wire === 0) st.isBuffering = r.readVarint() !== 0;
    else if (t.field === 16 && t.wire === 2) st.options = decodePlayerOptions(r.readBytes());
    else if (t.field === 20 && t.wire === 2) st.nextTracks.push(decodeProvidedTrack(r.readBytes()));
    else if (t.field === 21 && t.wire === 2) {
      var cm = decodeMapStringEntry(r.readBytes());
      if (cm.key) st.contextMetadata[cm.key] = cm.value;
    } else if (t.field === 22 && t.wire === 2) {
      var pm = decodeMapStringEntry(r.readBytes());
      if (pm.key) st.pageMetadata[pm.key] = pm.value;
    } else r.skip(t.wire);
  }
  return st;
}

function decodeCluster(bytes) {
  var r = new ProtoReader(bytes);
  var cluster = {
    changedTimestampMs: 0,
    activeDeviceId: '',
    playerState: null,
    devices: {},
    serverTimestampMs: 0,
    needsStateUpdates: false
  };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 0) cluster.changedTimestampMs = r.readVarint();
    else if (t.field === 2 && t.wire === 2) cluster.activeDeviceId = r.readString();
    else if (t.field === 3 && t.wire === 2) cluster.playerState = decodeRemoteState(r.readBytes());
    else if (t.field === 4 && t.wire === 2) {
      var entry = new ProtoReader(r.readBytes());
      var devKey = '';
      var devBytes = null;
      while (!entry.eof()) {
        var et = entry.readTag();
        if (!et) break;
        if (et.field === 1 && et.wire === 2) devKey = entry.readString();
        else if (et.field === 2 && et.wire === 2) devBytes = entry.readBytes();
        else entry.skip(et.wire);
      }
      if (devKey && devBytes) {
        cluster.devices[devKey] = decodeDeviceInfo(devBytes);
      }
    } else if (t.field === 9 && t.wire === 0) cluster.serverTimestampMs = r.readVarint();
    else if (t.field === 10 && t.wire === 0) cluster.needsStateUpdates = r.readVarint() !== 0;
    else r.skip(t.wire);
  }
  return cluster;
}

function decodeClusterUpdate(bytes) {
  var r = new ProtoReader(bytes);
  var update = { cluster: null, updateReason: 0, ackId: '' };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 2) update.cluster = decodeCluster(r.readBytes());
    else if (t.field === 2 && t.wire === 0) update.updateReason = r.readVarint();
    else if (t.field === 3 && t.wire === 2) update.ackId = r.readString();
    else r.skip(t.wire);
  }
  return update;
}

function decodeSetVolumeCommand(bytes) {
  var r = new ProtoReader(bytes);
  var cmd = { volume: 0, messageId: 0, sentByDeviceId: '' };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 0) cmd.volume = r.readVarint();
    else if (t.field === 2 && t.wire === 2) {
      var opts = new ProtoReader(r.readBytes());
      while (!opts.eof()) {
        var ot = opts.readTag();
        if (!ot) break;
        if (ot.field === 1 && ot.wire === 0) cmd.messageId = opts.readVarint();
        else opts.skip(ot.wire);
      }
    } else if (t.field === 5 && t.wire === 2) cmd.sentByDeviceId = r.readString();
    else r.skip(t.wire);
  }
  return cmd;
}

function decodeContextTrack(bytes) {
  var r = new ProtoReader(bytes);
  var ct = { uri: '', uid: '', gid: null };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 2) ct.uri = r.readString();
    else if (t.field === 2 && t.wire === 2) ct.uid = r.readString();
    else if (t.field === 3 && t.wire === 2) ct.gid = r.readBytes();
    else r.skip(t.wire);
  }
  return ct;
}

function decodeTransferState(bytes) {
  var r = new ProtoReader(bytes);
  var ts = {
    options: { shufflingContext: false, repeatingContext: false, repeatingTrack: false },
    playback: null,
    contextUri: '',
    queueUris: []
  };
  while (!r.eof()) {
    var t = r.readTag();
    if (!t) break;
    if (t.field === 1 && t.wire === 2) {
      ts.options = decodePlayerOptions(r.readBytes());
    } else if (t.field === 2 && t.wire === 2) {
      var pr = new ProtoReader(r.readBytes());
      var pb = { timestamp: 0, positionAsOfTimestamp: 0, playbackSpeed: 1, isPaused: false, currentTrack: null };
      while (!pr.eof()) {
        var pt = pr.readTag();
        if (!pt) break;
        if (pt.field === 1 && pt.wire === 0) pb.timestamp = pr.readVarint();
        else if (pt.field === 2 && pt.wire === 0) pb.positionAsOfTimestamp = pr.readVarint();
        else if (pt.field === 3 && pt.wire === 1) pb.playbackSpeed = pr.readDouble() || 1;
        else if (pt.field === 4 && pt.wire === 0) pb.isPaused = pr.readVarint() !== 0;
        else if (pt.field === 5 && pt.wire === 2) pb.currentTrack = decodeContextTrack(pr.readBytes());
        else pr.skip(pt.wire);
      }
      ts.playback = pb;
    } else if (t.field === 3 && t.wire === 2) {
      var sr = new ProtoReader(r.readBytes());
      while (!sr.eof()) {
        var st = sr.readTag();
        if (!st) break;
        if (st.field === 2 && st.wire === 2) {
          var cr = new ProtoReader(sr.readBytes());
          while (!cr.eof()) {
            var ct = cr.readTag();
            if (!ct) break;
            if (ct.field === 1 && ct.wire === 2) ts.contextUri = cr.readString();
            else cr.skip(ct.wire);
          }
        } else sr.skip(st.wire);
      }
    } else if (t.field === 4 && t.wire === 2) {
      var qr = new ProtoReader(r.readBytes());
      while (!qr.eof()) {
        var qt = qr.readTag();
        if (!qt) break;
        if (qt.field === 1 && qt.wire === 2) {
          var tr = decodeContextTrack(qr.readBytes());
          var uri = tr.uri || (tr.gid ? gidToBase62Uri(tr.gid) : '');
          if (isValidSpotifyItemUri(uri)) ts.queueUris.push(uri);
        } else qr.skip(qt.wire);
      }
    } else r.skip(t.wire);
  }
  return ts;
}

// ---------------------------------------------------------------------------
// Protobuf encoders matching wire.proto
// ---------------------------------------------------------------------------
function encodeCapabilities() {
  var w = new ProtoWriter();
  w.writeBool(2, true); // can_be_player
  w.writeBool(7, true); // is_observable
  w.writeUint(8, 100); // volume_steps
  w.writeString(9, 'audio/track'); // supported_types
  w.writeString(9, 'audio/episode');
  w.writeBool(10, true); // command_acks
  w.writeBool(15, true); // supports_playlist_v2
  w.writeBool(16, true); // is_controllable
  w.writeBool(19, true); // supports_transfer_command
  w.writeBool(20, true); // supports_command_request
  w.writeBool(22, true); // needs_full_player_state
  w.writeBool(23, true); // supports_gzip_pushes
  w.writeBool(25, true); // supports_set_options_command
  w.writeBool(35, true); // supports_ping_request
  return w;
}

function encodeDeviceInfo(deviceId, name, volumeRaw) {
  var w = new ProtoWriter();
  w.writeBool(1, true); // can_play
  w.writeUint(2, Math.max(0, Math.min(65535, Math.round(volumeRaw)))); // volume
  w.writeString(3, name || 'wisp'); // name
  w.writeMessage(4, encodeCapabilities()); // capabilities
  w.writeString(6, SPOTIFY_DESKTOP_VERSION); // device_software_version
  w.writeEnum(7, _localDeviceType); // device_type
  w.writeString(9, '3.2.6'); // spirc_version
  w.writeString(10, deviceId); // device_id
  w.writeBool(11, true); // is_private_session
  w.writeString(13, SPOTIFY_CLIENT_ID); // client_id
  w.writeString(14, 'spotify'); // brand
  w.writeString(15, _localDeviceModel); // model
  w.writeString(23, 'premium'); // license
  return w;
}

function normalizeImageUrlToSpotifyUri(url) {
  if (!url) return '';
  var prefix = 'https://i.scdn.co/image/';
  if (url.indexOf(prefix) === 0) {
    return 'spotify:image:' + url.slice(prefix.length);
  }
  return '';
}

function spotifyImageUriToUrl(uri) {
  if (!uri) return null;
  var s = String(uri).trim();
  if (!s) return null;
  if (s.indexOf('https://') === 0 || s.indexOf('http://') === 0) return s;
  var prefix = 'spotify:image:';
  if (s.indexOf(prefix) === 0) {
    return 'https://i.scdn.co/image/' + s.slice(prefix.length);
  }
  if (/^[0-9a-f]{20,}$/i.test(s)) {
    return 'https://i.scdn.co/image/' + s;
  }
  return null;
}

function encodeProvidedTrack(track, provider, index, contextUri) {
  var w = new ProtoWriter();
  var uri = formatSpotifyTrackUri(track) || ('spotify:track:' + track.id);
  w.writeString(1, uri);
  w.writeString(2, provider + ':' + index);
  w.writeMapEntry(3, 'title', track.title || '');
  var artistNames = (track.artists || []).map(function (a) { return a.name || ''; }).filter(Boolean).join(', ');
  if (artistNames) w.writeMapEntry(3, 'artist_name', artistNames);
  if (track.album && track.album.name) w.writeMapEntry(3, 'album_title', track.album.name);
  if (track.durationMs > 0) w.writeMapEntry(3, 'duration', String(Math.round(track.durationMs)));
  var imgUri = normalizeImageUrlToSpotifyUri(track.thumbnailUrl || (track.album && track.album.thumbnailUrl));
  if (imgUri) w.writeMapEntry(3, 'image_url', imgUri);
  if (contextUri) w.writeMapEntry(3, 'context_uri', contextUri);
  w.writeMapEntry(3, 'requested_uri', uri);
  w.writeMapEntry(3, 'track_player', 'audio');
  w.writeMapEntry(3, 'media.type', 'audio');
  w.writeString(6, provider);
  if (track.album && track.album.id) w.writeString(8, 'spotify:album:' + track.album.id);
  if (track.artists && track.artists[0] && track.artists[0].id) {
    w.writeString(10, 'spotify:artist:' + track.artists[0].id);
  }
  return w;
}

function encodeContextTrack(uri, uid) {
  var w = new ProtoWriter();
  w.writeString(1, uri);
  w.writeString(2, uid);
  return w;
}

function encodeOptions(shuffle, repeatMode) {
  var w = new ProtoWriter();
  w.writeBool(1, Boolean(shuffle));
  w.writeBool(2, repeatMode === 'context');
  w.writeBool(3, repeatMode === 'track');
  return w;
}

function encodeTransferData(state, contextUri, trackUri, nowMs, contextIndex) {
  var currentUid = 'context:' + (contextIndex || 0);
  var page = new ProtoWriter();
  page.writeMessage(4, encodeContextTrack(trackUri, currentUid));
  var queue = new ProtoWriter();
  var nexts = state.nextTracks || [];
  for (var i = 0; i < nexts.length && i < 10; i++) {
    var nt = nexts[i];
    var nUri = formatSpotifyTrackUri(nt);
    if (isValidSpotifyItemUri(nUri)) {
      queue.writeMessage(1, encodeContextTrack(nUri, 'queue:' + i));
    }
  }
  var ctx = new ProtoWriter();
  ctx.writeString(1, contextUri);
  ctx.writeMessage(5, page);

  var session = new ProtoWriter();
  session.writeMessage(2, ctx);
  session.writeString(3, currentUid);
  session.writeString(9, _sessionId);

  var playback = new ProtoWriter();
  playback.writeUint(1, nowMs);
  playback.writeUint(2, Math.max(0, Math.round(state.positionMs || 0)));
  playback.writeDouble(3, 1.0);
  playback.writeBool(4, Boolean(state.isPaused));
  playback.writeMessage(5, encodeContextTrack(trackUri, currentUid));

  var ts = new ProtoWriter();
  ts.writeMessage(1, encodeOptions(state.shuffle, state.repeatMode));
  ts.writeMessage(2, playback);
  ts.writeMessage(3, session);
  ts.writeMessage(4, queue);
  ts.writeString(8, _playbackId);
  return ts.toBytes();
}

function encodePlayOrigin() {
  var w = new ProtoWriter();
  w.writeString(1, 'partner_api_client');
  w.writeString(5, 'app_integration');
  return w;
}

function encodePutStateRequest(reason, isActive, volumeRaw, localState) {
  var nowMs = Date.now();
  var dev = new ProtoWriter();
  dev.writeMessage(1, encodeDeviceInfo(_localDeviceId, _localDeviceName, volumeRaw));

  if (isActive && localState && localState.track) {
    var t = localState.track;
    var trackUri = formatSpotifyTrackUri(t);
    var formattedCtx = formatSpotifyContextUri(localState);
    var contextUri = formattedCtx || trackUri;
    var contextIndex = Math.max(0, Math.floor(Number(localState.contextIndex) || 0));

    if (!_sessionId || _lastContextUri !== contextUri) {
      _sessionId = generateUuid();
      _lastContextUri = contextUri;
    }
    if (!_playbackId || _lastTrackUri !== trackUri) {
      _playbackId = generateHexId(32);
      _lastTrackUri = trackUri;
      _startedPlayingAt = nowMs;
      _hasBeenPlayingForMs = 0;
    } else if (_lastWasPlaying && _lastPublishAtMs > 0) {
      _hasBeenPlayingForMs += Math.max(0, nowMs - _lastPublishAtMs);
    }

    var nexts = localState.nextTracks || [];
    var prevs = localState.prevTracks || [];
    var queueKey = contextUri + '|' + trackUri + '|' + nexts.map(function (n) { return n.uri || n.id || ''; }).join(',');
    if (!_queueRevision || _lastQueueKey !== queueKey) {
      _queueRevision = generateHexId(32);
      _lastQueueKey = queueKey;
    }

    var ps = new ProtoWriter();
    ps.writeUint(1, nowMs); // timestamp
    ps.writeString(2, contextUri); // context_uri
    ps.writeString(3, 'context://' + contextUri); // context_url
    ps.writeMessage(5, encodePlayOrigin()); // play_origin
    var idx = new ProtoWriter();
    idx.writeUint(2, contextIndex);
    ps.writeMessage(6, idx); // index
    ps.writeMessage(7, encodeProvidedTrack(t, 'context', contextIndex, contextUri)); // track
    ps.writeString(8, _playbackId); // playback_id
    ps.writeDouble(9, 1.0); // playback_speed
    ps.writeUint(10, Math.max(0, Math.round(localState.positionMs || 0))); // position_as_of_timestamp
    ps.writeUint(11, Math.max(0, Math.round(localState.durationMs || t.durationMs || 0))); // duration
    ps.writeBool(12, true); // is_playing (Spotify keeps true even when paused)
    ps.writeBool(13, Boolean(localState.isPaused)); // is_paused
    ps.writeBool(14, Boolean(localState.isBuffering)); // is_buffering
    ps.writeMessage(16, encodeOptions(localState.shuffle, localState.repeatMode)); // options
    for (var p = 0; p < prevs.length && p < 5; p++) {
      var pt = prevs[p];
      var pUri = formatSpotifyTrackUri(pt);
      if (isValidSpotifyItemUri(pUri)) {
        ps.writeMessage(19, encodeProvidedTrack(pt, 'context', Math.max(0, contextIndex - prevs.length + p), contextUri));
      }
    }
    for (var i = 0; i < nexts.length && i < 10; i++) {
      var nt = nexts[i];
      var nUri = formatSpotifyTrackUri(nt);
      if (isValidSpotifyItemUri(nUri)) {
        ps.writeMessage(20, encodeProvidedTrack(nt, 'context', contextIndex + i + 1, contextUri));
      }
    }
    ps.writeMapEntry(21, 'uri', contextUri); // context_metadata
    ps.writeMapEntry(21, 'play_source', 'local_play');
    if (localState.contextName) {
      ps.writeMapEntry(21, 'context_description', String(localState.contextName));
    }
    ps.writeString(23, _sessionId); // session_id
    ps.writeString(24, _queueRevision); // queue_revision
    ps.writeUint(25, Math.max(0, Math.round(localState.positionMs || 0))); // position
    ps.writeString(39, _playbackId); // logical_playback_identifier

    dev.writeMessage(2, ps);
    dev.writeBytes(4, encodeTransferData(localState, contextUri, trackUri, nowMs, contextIndex));
    _lastWasPlaying = Boolean(localState.isPlaying && !localState.isPaused);
  } else {
    _lastWasPlaying = false;
    _startedPlayingAt = 0;
    _hasBeenPlayingForMs = 0;
  }

  _lastPublishAtMs = nowMs;

  var req = new ProtoWriter();
  req.writeMessage(2, dev);
  req.writeEnum(3, MEMBER_TYPE_CONNECT_STATE);
  req.writeBool(4, isActive);
  req.writeEnum(5, reason);
  req.writeUint(6, _messageId);
  _messageId = (_messageId + 1) % 2147483647;
  if (_lastCommandSender) {
    req.writeString(7, _lastCommandSender);
    req.writeUint(8, _lastCommandMessageId);
  }
  if (isActive && _startedPlayingAt > 0) {
    req.writeUint(9, _startedPlayingAt);
    req.writeUint(11, _hasBeenPlayingForMs);
  }
  req.writeUint(12, nowMs);
  return req.toBytes();
}

// ---------------------------------------------------------------------------
// Cluster normalization & event emission
// ---------------------------------------------------------------------------
function normalizeTrackView(pt) {
  if (!pt || !pt.uri || !isValidSpotifyItemUri(pt.uri)) return null;
  var parts = pt.uri.split(':');
  var id = parts.length >= 3 ? parts[parts.length - 1] : pt.uri;
  var md = pt.metadata || {};
  var artists = [];
  var seenArtistNames = Object.create(null);
  function addArtistName(name, uriOrId) {
    var cleanName = name ? String(name).trim() : '';
    if (!cleanName || seenArtistNames[cleanName]) return;
    seenArtistNames[cleanName] = true;
    var aid = '';
    if (uriOrId && typeof uriOrId === 'string') {
      var ap = uriOrId.split(':');
      aid = ap[ap.length - 1] || '';
    }
    artists.push({ id: aid, name: cleanName });
  }
  addArtistName(md.artist_name, pt.artistUri || md.artist_uri || '');
  for (var ai = 1; ai <= 5; ai++) {
    addArtistName(md['artist_name_' + ai], md['artist_uri_' + ai] || '');
  }
  if (artists.length === 0 && md.album_artist_name) {
    addArtistName(md.album_artist_name, md.album_artist_uri || '');
  }
  var album = null;
  if (md.album_title) {
    var albumId = '';
    if (pt.albumUri || md.album_uri) {
      var alp = String(pt.albumUri || md.album_uri).split(':');
      albumId = alp[alp.length - 1] || '';
    }
    album = { id: albumId, name: md.album_title };
  }
  var imageUri =
    md.image_xlarge_url ||
    md.image_large_url ||
    md.image_url ||
    md.image_small_url ||
    '';
  return {
    id: id,
    source: 'spotify',
    uri: pt.uri,
    title: md.title || id,
    artists: artists,
    album: album,
    thumbnailUrl: spotifyImageUriToUrl(imageUri),
    durationMs: Number(md.duration) || 0
  };
}

function normalizeClusterSnapshot(cluster) {
  var devices = [];
  var keys = Object.keys(cluster.devices || {});
  for (var i = 0; i < keys.length; i++) {
    var id = keys[i];
    var d = cluster.devices[id];
    if (!d || d.isOffline) continue;
    var caps = d.capabilities || {};
    var isLocal = id === _localDeviceId;
    devices.push({
      id: id,
      name: pickShownName(d),
      kind: DEVICE_TYPE_NAMES[d.deviceType] || 'unknown',
      isActive: id === cluster.activeDeviceId,
      isLocal: isLocal,
      canControl: Boolean(caps.isControllable && !caps.connectDisabled),
      volume: Math.max(0, Math.min(1, (d.volume || 0) / 65535)),
      supportsVolume: !caps.disableVolume,
      brand: d.brand || null,
      model: d.model || null
    });
  }

  var ps = cluster.playerState;
  var remotePlayer = null;
  if (ps) {
    var repeatMode = 'off';
    if (ps.options && ps.options.repeatingTrack) repeatMode = 'track';
    else if (ps.options && ps.options.repeatingContext) repeatMode = 'context';
    var queue = [];
    var nexts = ps.nextTracks || [];
    for (var j = 0; j < nexts.length && queue.length < 24; j++) {
      var nt = normalizeTrackView(nexts[j]);
      if (nt) queue.push(nt);
    }
    var ctxMeta = ps.contextMetadata || {};
    var pageMeta = ps.pageMetadata || {};
    var contextTitle =
      ctxMeta.context_description ||
      ctxMeta.context_title ||
      pageMeta.context_description ||
      pageMeta.context_title ||
      null;
    remotePlayer = {
      track: normalizeTrackView(ps.track),
      queue: queue,
      isPlaying: Boolean(ps.isPlaying),
      isPaused: Boolean(ps.isPaused),
      isBuffering: Boolean(ps.isBuffering),
      positionMs: ps.positionAsOfTimestamp || 0,
      timestampMs: ps.timestamp || 0,
      durationMs: ps.duration || 0,
      shuffle: Boolean(ps.options && ps.options.shufflingContext),
      repeatMode: repeatMode,
      contextUri: ps.contextUri || null,
      contextTitle: contextTitle
    };
  }

  return {
    activeDeviceId: cluster.activeDeviceId || null,
    localDeviceId: _localDeviceId,
    devices: devices,
    remotePlayer: remotePlayer,
    updatedAtMs: Date.now()
  };
}

function emitStatus(state, message) {
  wisp.handoff.emit({
    type: 'status',
    data: {
      state: state,
      localDeviceId: _localDeviceId || null,
      connectionId: _connectionId || null,
      message: message || null
    }
  });
}

function handleCluster(cluster) {
  if (!cluster) return;
  if (cluster.changedTimestampMs > 0 && cluster.changedTimestampMs < _lastClusterTimestamp) {
    return;
  }
  if (cluster.changedTimestampMs > _lastClusterTimestamp) {
    _lastClusterTimestamp = cluster.changedTimestampMs;
  }
  _latestCluster = cluster;
  var snapshot = normalizeClusterSnapshot(cluster);
  wisp.handoff.emit({ type: 'cluster', data: snapshot });

  if (
    _isLocalActive &&
    cluster.activeDeviceId &&
    cluster.activeDeviceId !== _localDeviceId
  ) {
    _isLocalActive = false;
    wisp.handoff.emit({ type: 'yield', reason: 'remote_device_active' });
  }
}

// ---------------------------------------------------------------------------
// Auth & HTTP helpers
// ---------------------------------------------------------------------------
async function getAuthSession(forceRefresh) {
  var session = await wisp.auth.getTokens({
    serviceId: 'spotify',
    forceRefresh: Boolean(forceRefresh)
  });
  if (!session || !session.accessToken) return null;
  if (session.deviceId) {
    _localDeviceId = String(session.deviceId);
  } else if (!_localDeviceId) {
    var stored = await wisp.storage.get('local_device_id');
    if (stored) {
      _localDeviceId = String(stored);
    } else {
      _localDeviceId = generateHexId(40);
      await wisp.storage.set('local_device_id', _localDeviceId);
    }
  }
  if (!_hostDeviceNameSet && session.deviceName) {
    _localDeviceName = String(session.deviceName);
  }
  if (session.username) {
    _localUsername = String(session.username);
  }
  return session;
}

async function connectRequest(method, path, opts) {
  var options = opts || {};
  var session = await getAuthSession(false);
  if (!session) return { ok: false, status: 401, error: 'Spotify account not authenticated' };

  var headers = {
    'Authorization': 'Bearer ' + session.accessToken,
    'User-Agent': SPOTIFY_USER_AGENT,
    'App-Platform': 'Win32',
    'Spotify-App-Version': SPOTIFY_DESKTOP_VERSION
  };
  if (_connectionId) {
    headers['X-Spotify-Connection-Id'] = _connectionId;
  }
  if (options.isProtobuf) {
    headers['Content-Type'] = 'application/x-protobuf';
    headers['Accept'] = 'application/x-protobuf';
  } else {
    headers['Content-Type'] = 'application/json';
    headers['Accept'] = 'application/json';
  }

  var fetchOpts = {
    method: method,
    headers: headers,
    responseType: options.isProtobuf ? 'base64' : 'text',
    label: 'SpotifyConnect ' + method + ' ' + path
  };
  if (options.bodyBytes) {
    fetchOpts.body = options.bodyBytes;
  } else if (options.jsonBody !== undefined) {
    fetchOpts.body = JSON.stringify(options.jsonBody);
  }

  var res = await wisp.fetch(CONNECT_BASE + '/' + path, fetchOpts);
  if (res.status === 401 && !options._retriedAuth) {
    var refreshed = await getAuthSession(true);
    if (refreshed && refreshed.accessToken) {
      return await connectRequest(method, path, Object.assign({}, options, { _retriedAuth: true }));
    }
  }

  var ok = res.status >= 200 && res.status < 300;
  var out = { ok: ok, status: res.status };
  if (ok && options.isProtobuf && res.bytes) {
    out.bytes = await res.bytes();
  } else if (!ok) {
    out.error = 'HTTP ' + res.status;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Dealer WebSocket & Heartbeat
// ---------------------------------------------------------------------------
function clearTimers() {
  if (_heartbeatTimer !== null) {
    clearTimeout(_heartbeatTimer);
    _heartbeatTimer = null;
  }
  if (_pongTimer !== null) {
    clearTimeout(_pongTimer);
    _pongTimer = null;
  }
  if (_reconnectTimer !== null) {
    clearTimeout(_reconnectTimer);
    _reconnectTimer = null;
  }
}

function scheduleHeartbeat(epoch) {
  if (_heartbeatTimer !== null) clearTimeout(_heartbeatTimer);
  _heartbeatTimer = setTimeout(function () {
    if (!_running || epoch !== _connectEpoch || _wsId <= 0) return;
    wisp.ws.send(_wsId, JSON.stringify({ type: 'ping' }));
    if (_pongTimer !== null) clearTimeout(_pongTimer);
    _pongTimer = setTimeout(function () {
      if (!_running || epoch !== _connectEpoch) return;
      emitStatus('reconnecting', 'Dealer heartbeat timed out');
      reconnectAfter(MIN_RECONNECT_MS);
    }, HEARTBEAT_TIMEOUT_MS);
    scheduleHeartbeat(epoch);
  }, HEARTBEAT_INTERVAL_MS);
}

function reconnectAfter(delayMs) {
  clearTimers();
  if (_wsId > 0) {
    var oldId = _wsId;
    _wsId = -1;
    try { wisp.ws.close(oldId, 1000, 'reconnect'); } catch (_) {}
  }
  _connectionId = '';
  if (!_running) return;
  _reconnectTimer = setTimeout(function () {
    _reconnectTimer = null;
    if (_running) openDealer();
  }, delayMs);
}

async function handleDealerRequest(msg) {
  var key = msg.key;
  if (!key || typeof key !== 'string') return;
  var ident = msg.message_ident || '';
  var success = key === _lastRequestKey || ident === 'hm://connect-state/v1/ping';

  if (!success && ident === 'hm://connect-state/v1/player/command') {
    var body = null;
    if (msg.payload && msg.payload.compressed) {
      var rawBytes = await decodeDealerPayload(msg.payload.compressed);
      if (rawBytes) {
        try { body = JSON.parse(utf8Decode(rawBytes)); } catch (_) {}
      }
    } else if (msg.payload && typeof msg.payload === 'object') {
      body = msg.payload;
    }

    if (body && body.command) {
      var cmd = body.command;
      var sender = body.sent_by_device_id ? String(body.sent_by_device_id) : '';
      var msgId = Number(body.message_id) || 0;
      console.log(
        '[Spotify/Connect] Incoming command: endpoint=' +
        String(cmd.endpoint || '') +
        ' context=' +
        String((cmd.context && cmd.context.uri) || '')
      );
      var normalized = normalizeIncomingCommand(cmd);
      if (normalized) {
        _lastCommandSender = sender;
        _lastCommandMessageId = msgId;
        _lastRequestKey = key;
        if (normalized.action === 'play' || normalized.action === 'transfer') {
          _isLocalActive = true;
        }
        wisp.handoff.emit({
          type: 'command',
          data: {
            action: normalized.action,
            payload: normalized.payload,
            senderDeviceId: sender || null,
            messageIdent: ident
          }
        });
        success = true;
      } else {
        console.log(
          '[Spotify/Connect] Ignored unsupported command endpoint=' +
          String(cmd.endpoint || '')
        );
      }
    }
  }

  if (_wsId > 0) {
    try {
      await wisp.ws.send(_wsId, JSON.stringify({
        type: 'reply',
        key: key,
        payload: { success: success }
      }));
    } catch (_) {}
  }
}

function extractNormalizedOptions(opts) {
  if (!opts || typeof opts !== 'object') return null;
  var out = {};
  var hasAny = false;
  if (opts.shuffling_context !== undefined) {
    out.shuffle = Boolean(opts.shuffling_context);
    hasAny = true;
  }
  if (opts.repeating_track !== undefined || opts.repeating_context !== undefined) {
    out.repeatMode = opts.repeating_track ? 'track' : (opts.repeating_context ? 'context' : 'off');
    hasAny = true;
  }
  return hasAny ? out : null;
}

function normalizeIncomingCommand(cmd) {
  var ep = String(cmd.endpoint || '').toLowerCase();
  if (ep === 'pause' || ep === 'resume') {
    return { action: ep, payload: {} };
  }
  if (ep === 'seek_to') {
    var pos = Number(cmd.value !== undefined ? cmd.value : cmd.position) || 0;
    return { action: 'seek', payload: { positionMs: pos } };
  }
  if (ep === 'skip_next' || ep === 'skip_to_next_track') {
    var nextUri = cmd.track && cmd.track.uri ? String(cmd.track.uri) : null;
    return { action: 'skip_next', payload: nextUri ? { trackUri: nextUri } : {} };
  }
  if (ep === 'skip_prev' || ep === 'skip_to_prev_track') {
    return { action: 'skip_prev', payload: {} };
  }
  if (ep === 'set_shuffling_context') {
    return { action: 'set_shuffle', payload: { enabled: Boolean(cmd.value) } };
  }
  if (ep === 'set_repeating_track') {
    return { action: 'set_repeat', payload: { mode: cmd.value ? 'track' : 'off' } };
  }
  if (ep === 'set_repeating_context') {
    return { action: 'set_repeat', payload: { mode: cmd.value ? 'context' : 'off' } };
  }
  if (ep === 'set_options') {
    var optPayload = extractNormalizedOptions(cmd);
    if (!optPayload) return null;
    return { action: 'set_options', payload: optPayload };
  }
  if (ep === 'set_queue') {
    var rawNext = Array.isArray(cmd.next_tracks) ? cmd.next_tracks : [];
    var nextUris = [];
    for (var n = 0; n < rawNext.length && n < 25; n++) {
      var candidate = rawNext[n] && rawNext[n].uri ? String(rawNext[n].uri) : '';
      if (isValidSpotifyItemUri(candidate)) {
        nextUris.push(candidate);
      }
    }
    return { action: 'set_queue', payload: { nextTracks: nextUris } };
  }
  if (ep === 'add_to_queue' || ep === 'play_as_next_in_queue') {
    var qUri = cmd.track && cmd.track.uri ? String(cmd.track.uri) : '';
    if (!isValidSpotifyItemUri(qUri)) return null;
    return {
      action: ep === 'play_as_next_in_queue' ? 'play_next' : 'add_to_queue',
      payload: { uri: qUri }
    };
  }
  if (ep === 'play') {
    var opts = cmd.options || {};
    var skip = opts.skip_to || {};
    var contextUri = cmd.context && cmd.context.uri ? String(cmd.context.uri) : '';
    var trackUri = skip.track_uri ? String(skip.track_uri) : '';
    var trackUid = skip.track_uid ? String(skip.track_uid) : '';
    var trackIndex = skip.track_index !== undefined && skip.track_index !== null
      ? Number(skip.track_index)
      : null;
    var tracks = [];
    if (cmd.context && cmd.context.pages && cmd.context.pages[0] && cmd.context.pages[0].tracks) {
      var list = cmd.context.pages[0].tracks;
      for (var i = 0; i < list.length && i < 50; i++) {
        if (list[i] && list[i].uri && isValidSpotifyItemUri(list[i].uri)) {
          tracks.push(list[i].uri);
        }
      }
    }
    if (tracks.length === 0 && trackUri && isValidSpotifyItemUri(trackUri)) {
      tracks.push(trackUri);
    }
    var overrideOpts = extractNormalizedOptions(opts.player_options_override);
    var playPayload = {
      tracks: tracks,
      startIndex: trackIndex !== null && !isNaN(trackIndex) ? trackIndex : 0,
      positionMs: Number(opts.seek_to) || 0,
      play: !opts.initially_paused
    };
    if (contextUri) {
      playPayload.contextUri = contextUri;
      var parsedPlayCtx = parseSpotifyContextUri(contextUri);
      if (parsedPlayCtx) {
        playPayload.contextType = parsedPlayCtx.contextType;
        playPayload.contextId = parsedPlayCtx.contextId;
        playPayload.contextSource = parsedPlayCtx.contextSource;
        if (parsedPlayCtx.contextName) playPayload.contextName = parsedPlayCtx.contextName;
      }
    }
    if (trackUri) playPayload.trackUri = trackUri;
    if (trackUid) playPayload.trackUid = trackUid;
    if (trackIndex !== null && !isNaN(trackIndex)) playPayload.trackIndex = trackIndex;
    if (overrideOpts) playPayload.options = overrideOpts;
    return {
      action: 'play',
      payload: playPayload
    };
  }
  if (ep === 'transfer') {
    if (!cmd.data) return null;
    var rawBytes = base64ToBytes(cmd.data);
    var ts = decodeTransferState(rawBytes);
    var pb = ts.playback;
    if (!pb || !pb.currentTrack) return null;
    var currentUri = pb.currentTrack.uri || (pb.currentTrack.gid ? gidToBase62Uri(pb.currentTrack.gid) : '');
    if (!isValidSpotifyItemUri(currentUri)) return null;
    var posMs = Math.max(0, pb.positionAsOfTimestamp || 0);
    var restorePos = (cmd.options && cmd.options.restore_position) ? String(cmd.options.restore_position).toLowerCase() : '';
    if (!pb.isPaused && restorePos !== 'last_known' && pb.timestamp > 0) {
      var elapsed = Date.now() - pb.timestamp;
      if (elapsed > 0 && elapsed < 300000) {
        posMs += Math.round(elapsed * (pb.playbackSpeed || 1));
      }
    }
    var restorePaused = (cmd.options && cmd.options.restore_paused) ? String(cmd.options.restore_paused).toLowerCase() : '';
    var paused = restorePaused === 'pause' ? true : (restorePaused === 'resume' ? false : pb.isPaused);
    var allTracks = [currentUri];
    for (var k = 0; k < ts.queueUris.length; k++) {
      if (ts.queueUris[k] !== currentUri) allTracks.push(ts.queueUris[k]);
    }
    var transferPayload = {
      tracks: allTracks,
      trackUri: currentUri,
      queueUris: ts.queueUris,
      startIndex: 0,
      positionMs: posMs,
      play: !paused
    };
    if (ts.contextUri) {
      transferPayload.contextUri = ts.contextUri;
      var parsedTransferCtx = parseSpotifyContextUri(ts.contextUri);
      if (parsedTransferCtx) {
        transferPayload.contextType = parsedTransferCtx.contextType;
        transferPayload.contextId = parsedTransferCtx.contextId;
        transferPayload.contextSource = parsedTransferCtx.contextSource;
        if (parsedTransferCtx.contextName) transferPayload.contextName = parsedTransferCtx.contextName;
      }
    }
    if (pb.currentTrack.uid) transferPayload.trackUid = pb.currentTrack.uid;
    var tsOpts = extractNormalizedOptions(ts.options);
    if (tsOpts) transferPayload.options = tsOpts;
    return {
      action: 'transfer',
      payload: transferPayload
    };
  }
  return null;
}

async function handleDealerMessage(msg, epoch) {
  if (!_running || epoch !== _connectEpoch) return;
  if (msg.type === 'pong') {
    if (_pongTimer !== null) {
      clearTimeout(_pongTimer);
      _pongTimer = null;
    }
    return;
  }
  if (msg.type === 'ping') {
    if (_wsId > 0) {
      try { await wisp.ws.send(_wsId, JSON.stringify({ type: 'pong' })); } catch (_) {}
    }
    return;
  }
  if (!_connectionId && msg.headers && msg.headers['Spotify-Connection-Id']) {
    _connectionId = String(msg.headers['Spotify-Connection-Id']);
    var regBody = encodePutStateRequest(PUT_STATE_REASON.NEW_CONNECTION, false, _lastVolumeRaw, null);
    var regRes = await connectRequest('PUT', 'devices/' + _localDeviceId, {
      isProtobuf: true,
      bodyBytes: regBody
    });
    if (!regRes.ok) {
      var delay = (regRes.status === 429 || regRes.status === 403) ? RATE_LIMIT_RECONNECT_MS : _reconnectDelayMs;
      _reconnectDelayMs = Math.min(MAX_RECONNECT_MS, _reconnectDelayMs * 2);
      emitStatus('reconnecting', regRes.error || 'Registration failed');
      reconnectAfter(delay);
      return;
    }
    _reconnectDelayMs = MIN_RECONNECT_MS;
    emitStatus('connected', 'Ready');
    if (regRes.bytes && regRes.bytes.length > 0) {
      var regCluster = decodeCluster(regRes.bytes);
      handleCluster(regCluster);
    }
    scheduleHeartbeat(epoch);
    return;
  }
  if (msg.type === 'message' && msg.uri && msg.payloads && msg.payloads[0]) {
    var prefix = 'hm://connect-state/v1/';
    if (msg.uri.indexOf(prefix) !== 0) return;
    var sub = msg.uri.slice(prefix.length);
    var decoded = await decodeDealerPayload(msg.payloads[0]);
    if (!decoded) return;
    if (sub === 'cluster') {
      var upd = decodeClusterUpdate(decoded);
      if (upd.cluster) handleCluster(upd.cluster);
    } else if (sub === 'connect/volume') {
      var vCmd = decodeSetVolumeCommand(decoded);
      _lastCommandSender = vCmd.sentByDeviceId || '';
      _lastCommandMessageId = vCmd.messageId || 0;
      _lastVolumeRaw = Math.max(0, Math.min(65535, vCmd.volume));
      wisp.handoff.emit({
        type: 'command',
        data: {
          action: 'set_volume',
          payload: { volume: _lastVolumeRaw / 65535 },
          senderDeviceId: vCmd.sentByDeviceId || null
        }
      });
    }
    return;
  }
  if (msg.type === 'request') {
    await handleDealerRequest(msg);
  }
}

async function openDealer() {
  var epoch = ++_connectEpoch;
  emitStatus('connecting', 'Connecting to Spotify Connect...');
  var session = await getAuthSession(false);
  if (!session) {
    emitStatus('error', 'Spotify account not authenticated');
    return { ok: false, status: 401, error: 'Spotify account not authenticated' };
  }
  var url = DEALER_BASE + '?access_token=' + encodeURIComponent(session.accessToken);
  try {
    var wsId = await wisp.ws.connect(url, {
      headers: {
        'User-Agent': SPOTIFY_USER_AGENT,
        'App-Platform': 'Win32',
        'Spotify-App-Version': SPOTIFY_DESKTOP_VERSION
      },
      onEvent: function (evt) {
        if (!_running || epoch !== _connectEpoch) return;
        if (!evt) return;
        if (evt.type === 'message' && !evt.isBinary && evt.data) {
          var parsed = null;
          try { parsed = JSON.parse(evt.data); } catch (_) {}
          if (parsed) {
            handleDealerMessage(parsed, epoch).catch(function (e) {
              console.error('Dealer message error: ' + e);
            });
          }
        } else if (evt.type === 'close' || evt.type === 'error') {
          var nextDelay = _reconnectDelayMs;
          _reconnectDelayMs = Math.min(MAX_RECONNECT_MS, _reconnectDelayMs * 2);
          emitStatus('reconnecting', evt.message || evt.reason || 'Disconnected');
          reconnectAfter(nextDelay);
        }
      }
    });
    _wsId = wsId;
    return { ok: true };
  } catch (e) {
    var d = _reconnectDelayMs;
    _reconnectDelayMs = Math.min(MAX_RECONNECT_MS, _reconnectDelayMs * 2);
    emitStatus('reconnecting', String(e));
    reconnectAfter(d);
    return { ok: false, error: String(e) };
  }
}

// ---------------------------------------------------------------------------
// Public cartridge exports
// ---------------------------------------------------------------------------
async function isConfigured() {
  var session = await getAuthSession(false);
  return Boolean(session && session.accessToken);
}

async function start(opts) {
  if (opts && typeof opts === 'object') {
    if (opts.deviceName !== undefined && opts.deviceName !== null) {
      var nextName = String(opts.deviceName).trim();
      if (nextName) {
        _localDeviceName = nextName;
        _hostDeviceNameSet = true;
      }
    }
    if (opts.deviceKind !== undefined && opts.deviceKind !== null) {
      var kind = String(opts.deviceKind).trim().toLowerCase();
      if (kind === 'smartphone' || kind === 'mobile') {
        _localDeviceType = DEVICE_TYPE_SMARTPHONE;
        _localDeviceModel = 'Mobile';
      } else if (kind === 'tablet') {
        _localDeviceType = DEVICE_TYPE_TABLET;
        _localDeviceModel = 'Tablet';
      } else {
        _localDeviceType = DEVICE_TYPE_COMPUTER;
        _localDeviceModel = 'PC desktop';
      }
    }
  }
  if (_running && _wsId > 0) return { ok: true };
  _running = true;
  _reconnectDelayMs = MIN_RECONNECT_MS;
  return await openDealer();
}

async function stop() {
  _running = false;
  _connectEpoch++;
  clearTimers();
  var hadConnection = Boolean(_connectionId && _localDeviceId);
  var wsId = _wsId;
  _wsId = -1;
  if (hadConnection) {
    try {
      await connectRequest('DELETE', 'devices/' + _localDeviceId, { isProtobuf: true });
    } catch (_) {}
  }
  _connectionId = '';
  _isLocalActive = false;
  if (wsId > 0) {
    try { await wisp.ws.close(wsId, 1000, 'stopped'); } catch (_) {}
  }
  emitStatus('disconnected', 'Stopped');
  return { ok: true };
}

async function refresh() {
  if (!_localDeviceId || !_connectionId) {
    if (_running && _wsId <= 0) return await openDealer();
    return { ok: false, error: 'Not connected' };
  }
  var res = await connectRequest('GET', 'cluster?device_id=' + encodeURIComponent(_localDeviceId), {
    isProtobuf: true
  });
  if (res.ok && res.bytes && res.bytes.length > 0) {
    handleCluster(decodeCluster(res.bytes));
  }
  return { ok: res.ok, status: res.status, error: res.error };
}

async function publishLocalState(state) {
  if (!_running || !_connectionId || !_localDeviceId) {
    return { ok: true };
  }
  var s = state || {};
  var volRaw = Math.max(0, Math.min(65535, Math.round((Number(s.volume !== undefined ? s.volume : _lastVolumeRaw / 65535) || 0) * 65535)));
  var hasSpotifyTrack = Boolean(s.track && formatSpotifyTrackUri(s.track));
  var shouldBeActive = hasSpotifyTrack && (Boolean(s.isPlaying) || (Boolean(s.isPaused) && _isLocalActive));

  if (_isLocalActive && !shouldBeActive) {
    _isLocalActive = false;
    var inactiveRes = await connectRequest('PUT', 'devices/' + _localDeviceId + '/inactive?notify=false', {
      isProtobuf: true
    });
    return { ok: inactiveRes.ok, status: inactiveRes.status, error: inactiveRes.error };
  }

  var reason = shouldBeActive
    ? PUT_STATE_REASON.PLAYER_STATE_CHANGED
    : (volRaw !== _lastVolumeRaw ? PUT_STATE_REASON.VOLUME_CHANGED : PUT_STATE_REASON.PLAYER_STATE_CHANGED);
  _lastVolumeRaw = volRaw;
  _isLocalActive = shouldBeActive;

  var body = encodePutStateRequest(reason, shouldBeActive, volRaw, s);
  var res = await connectRequest('PUT', 'devices/' + _localDeviceId, {
    isProtobuf: true,
    bodyBytes: body
  });
  if (res.ok && res.bytes && res.bytes.length > 0) {
    handleCluster(decodeCluster(res.bytes));
  }
  return { ok: res.ok, status: res.status, error: res.error };
}

async function transferTo(targetDeviceId, opts) {
  if (!targetDeviceId) return { ok: false, error: 'targetDeviceId required' };
  if (!_localDeviceId || !_connectionId) return { ok: false, error: 'Not connected' };
  var options = opts || {};
  var fromId = (_latestCluster && _latestCluster.activeDeviceId) ? _latestCluster.activeDeviceId : _localDeviceId;
  if (fromId === targetDeviceId) return { ok: true };
  var play = options.play !== false;
  var res = await connectRequest('POST', 'connect/transfer/from/' + fromId + '/to/' + targetDeviceId, {
    jsonBody: {
      transfer_options: {
        restore_paused: play ? 'resume' : 'pause',
        restore_position: 'extrapolate'
      }
    }
  });
  if (res.ok) {
    _isLocalActive = targetDeviceId === _localDeviceId;
  }
  return { ok: res.ok, status: res.status, error: res.error };
}

async function sendCommand(cmdObj) {
  if (!_localDeviceId || !_connectionId) return { ok: false, error: 'Not connected' };
  var c = cmdObj || {};
  var action = String(c.action || '').toLowerCase();
  var payload = c.payload || {};
  var target = c.targetDeviceId || (_latestCluster && _latestCluster.activeDeviceId) || '';
  if (!target) return { ok: false, error: 'No target device' };

  var commandBody = null;
  if (action === 'resume') commandBody = { endpoint: 'resume' };
  else if (action === 'pause') commandBody = { endpoint: 'pause' };
  else if (action === 'seek') {
    var ms = Math.max(0, Math.round(Number(payload.positionMs) || 0));
    commandBody = { endpoint: 'seek_to', value: ms, position: ms };
  } else if (action === 'skip_next') commandBody = { endpoint: 'skip_next' };
  else if (action === 'skip_prev') commandBody = { endpoint: 'skip_prev' };
  else if (action === 'set_shuffle') commandBody = { endpoint: 'set_shuffling_context', value: Boolean(payload.enabled) };
  else if (action === 'set_repeat') {
    var mode = String(payload.mode || 'off').toLowerCase();
    var optRes = await connectRequest('POST', 'player/command/from/' + _localDeviceId + '/to/' + target, {
      jsonBody: {
        command: {
          endpoint: 'set_options',
          repeating_context: mode === 'context',
          repeating_track: mode === 'track'
        },
        connection_type: 'CONNECT',
        intent_id: generateUuid()
      }
    });
    if (optRes.ok) {
      return { ok: true, status: optRes.status };
    }
    var r1 = await connectRequest('POST', 'player/command/from/' + _localDeviceId + '/to/' + target, {
      jsonBody: {
        command: { endpoint: 'set_repeating_context', value: mode === 'context' },
        connection_type: 'CONNECT',
        intent_id: generateUuid()
      }
    });
    var r2 = await connectRequest('POST', 'player/command/from/' + _localDeviceId + '/to/' + target, {
      jsonBody: {
        command: { endpoint: 'set_repeating_track', value: mode === 'track' },
        connection_type: 'CONNECT',
        intent_id: generateUuid()
      }
    });
    return { ok: Boolean(r1.ok && r2.ok), status: r2.status || r1.status, error: r2.error || r1.error };
  } else if (action === 'play_context') {
    var ctxUri = formatSpotifyContextUri(payload);
    var ctxObj = payload.context && typeof payload.context === 'object' && payload.context.uri
      ? payload.context
      : (ctxUri ? { uri: ctxUri, url: 'context://' + ctxUri } : {});
    var playOpts = { initially_paused: payload.play === false };
    var targetTrackUri = payload.trackUri
      ? String(payload.trackUri)
      : formatSpotifyTrackUri(payload.trackId, payload.trackSource);
    if (targetTrackUri) {
      playOpts.skip_to = { track_uri: targetTrackUri };
    }
    commandBody = {
      endpoint: 'play',
      context: ctxObj,
      options: playOpts
    };
  } else {
    return { ok: false, error: 'Unsupported action: ' + action };
  }

  var res = await connectRequest('POST', 'player/command/from/' + _localDeviceId + '/to/' + target, {
    jsonBody: {
      command: commandBody,
      connection_type: 'CONNECT',
      intent_id: generateUuid()
    }
  });
  return { ok: res.ok, status: res.status, error: res.error };
}

async function setVolume(targetDeviceId, volume01) {
  if (!_localDeviceId || !_connectionId) return { ok: false, error: 'Not connected' };
  var target = targetDeviceId || (_latestCluster && _latestCluster.activeDeviceId) || '';
  if (!target) return { ok: false, error: 'No target device' };
  var raw = Math.max(0, Math.min(65535, Math.round((Number(volume01) || 0) * 65535)));
  var res = await connectRequest('PUT', 'connect/volume/from/' + _localDeviceId + '/to/' + target, {
    jsonBody: {
      volume: raw,
      connection_type: 'CONNECT'
    }
  });
  return { ok: res.ok, status: res.status, error: res.error };
}

module.exports = {
  isConfigured: isConfigured,
  start: start,
  stop: stop,
  refresh: refresh,
  publishLocalState: publishLocalState,
  transferTo: transferTo,
  sendCommand: sendCommand,
  setVolume: setVolume
};
