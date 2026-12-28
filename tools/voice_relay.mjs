#!/usr/bin/env node
// JHRail 语音 / 运行数据中继（无第三方依赖）
// 用法：node tools/voice_relay.mjs [--port 8765] [--host 0.0.0.0]
// 客户端在首页「联机」页填写：<本机或公网 IP/域名>:<端口>，联机号一致即可互通。
// 公网部署建议放在 nginx/caddy 后面并启用 TLS，客户端填 wss://域名/路径。

import http from "node:http";
import crypto from "node:crypto";
import os from "node:os";

const args = process.argv.slice(2);
function opt(name, fallback) {
  const i = args.indexOf("--" + name);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
}
const PORT = parseInt(opt("port", "8765"), 10);
const HOST = opt("host", "0.0.0.0");
const MAX_PAYLOAD = 96 * 1024;
const VOICE_OPCODE = 0x01;

const rooms = new Map(); // room -> Set<client>
let slotSeq = 0;
let idSeq = 0;

function log(...parts) {
  const t = new Date().toLocaleTimeString("zh-CN", { hour12: false });
  console.log(`[${t}]`, ...parts);
}

function wsFrame(opcode, payload) {
  const len = payload.length;
  let head;
  if (len < 126) {
    head = Buffer.alloc(2);
    head[1] = len;
  } else if (len < 65536) {
    head = Buffer.alloc(4);
    head[1] = 126;
    head.writeUInt16BE(len, 2);
  } else {
    head = Buffer.alloc(10);
    head[1] = 127;
    head.writeBigUInt64BE(BigInt(len), 2);
  }
  head[0] = 0x80 | opcode;
  return Buffer.concat([head, payload]);
}

function sendText(c, obj) {
  if (!c.socket.writable) return;
  try {
    c.socket.write(wsFrame(0x1, Buffer.from(JSON.stringify(obj), "utf8")));
  } catch (e) {
    dropClient(c, "write error");
  }
}

function sendBinary(c, buf) {
  if (!c.socket.writable) return;
  try {
    c.socket.write(wsFrame(0x2, buf));
  } catch (e) {
    dropClient(c, "write error");
  }
}

function peerInfo(c) {
  return {
    id: c.id,
    slot: c.slot,
    name: c.name,
    train: c.train,
    line: c.line || "",
    route: c.state.route || "",
    s: c.state.s || 0,
    v: c.state.v || 0,
  };
}

function roomPeers(room, exceptId) {
  const set = rooms.get(room);
  const out = [];
  if (!set) return out;
  for (const c of set) {
    if (c.id === exceptId) continue;
    out.push(peerInfo(c));
  }
  return out;
}

function broadcast(room, exceptId, obj) {
  const set = rooms.get(room);
  if (!set) return;
  const data = Buffer.from(JSON.stringify(obj), "utf8");
  const frame = wsFrame(0x1, data);
  for (const c of set) {
    if (c.id === exceptId) continue;
    if (!c.socket.writable) continue;
    try {
      c.socket.write(frame);
    } catch (e) {
      dropClient(c, "write error");
    }
  }
}

function joinRoom(c, room) {
  if (c.room === room) return;
  if (c.room) leaveRoom(c, "switch");
  c.room = room;
  if (!rooms.has(room)) rooms.set(room, new Set());
  rooms.get(room).add(c);
}

function leaveRoom(c, reason) {
  const set = rooms.get(c.room);
  if (!set) return;
  set.delete(c);
  if (set.size === 0) rooms.delete(c.room);
  broadcast(c.room, c.id, { t: "peer_leave", id: c.id, reason });
  log(`离开房间 ${c.room}：${c.name}#${c.id}（${reason}），剩 ${set.size} 人`);
  c.room = "";
}

function dropClient(c, reason) {
  if (c.closed) return;
  c.closed = true;
  if (c.room) leaveRoom(c, reason);
  try {
    c.socket.destroy();
  } catch (e) {}
}

// ---- 极简 WebSocket 帧解析（客户端到服务端的帧一定带掩码）----
function parseFrames(c) {
  for (;;) {
    const buf = c.buf;
    if (buf.length < 2) return;
    const b0 = buf[0];
    const b1 = buf[1];
    const fin = (b0 & 0x80) !== 0;
    const opcode = b0 & 0x0f;
    const masked = (b1 & 0x80) !== 0;
    let len = b1 & 0x7f;
    let off = 2;
    if (len === 126) {
      if (buf.length < 4) return;
      len = buf.readUInt16BE(2);
      off = 4;
    } else if (len === 127) {
      if (buf.length < 10) return;
      const big = buf.readBigUInt64BE(2);
      if (big > BigInt(MAX_PAYLOAD)) {
        dropClient(c, "payload too large");
        return;
      }
      len = Number(big);
      off = 10;
    }
    if (len > MAX_PAYLOAD) {
      dropClient(c, "payload too large");
      return;
    }
    const maskLen = masked ? 4 : 0;
    if (buf.length < off + maskLen + len) return;
    let payload = buf.subarray(off + maskLen, off + maskLen + len);
    if (masked) {
      const mask = buf.subarray(off, off + 4);
      const out = Buffer.allocUnsafe(len);
      for (let i = 0; i < len; i++) out[i] = payload[i] ^ mask[i & 3];
      payload = out;
    } else {
      payload = Buffer.from(payload);
    }
    c.buf = buf.subarray(off + maskLen + len);
    handleFrame(c, opcode, fin, payload);
    if (c.closed) return;
  }
}

function handleFrame(c, opcode, fin, payload) {
  if (opcode === 0x8) {
    dropClient(c, "close");
    return;
  }
  if (opcode === 0x9) {
    try {
      c.socket.write(wsFrame(0xa, payload));
    } catch (e) {}
    return;
  }
  if (opcode === 0xa) {
    c.alive = true;
    return;
  }
  if (opcode === 0x0) {
    if (c.frag) {
      c.frag.chunks.push(payload);
      if (fin) {
        const whole = Buffer.concat(c.frag.chunks);
        const op = c.frag.opcode;
        c.frag = null;
        handleFrame(c, op, true, whole);
      }
    }
    return;
  }
  if (opcode === 0x1 || opcode === 0x2) {
    if (!fin) {
      c.frag = { opcode, chunks: [payload] };
      return;
    }
    if (opcode === 0x1) handleText(c, payload.toString("utf8"));
    else handleBinary(c, payload);
  }
}

function handleText(c, text) {
  let msg;
  try {
    msg = JSON.parse(text);
  } catch (e) {
    sendText(c, { t: "err", msg: "消息不是合法 JSON" });
    return;
  }
  if (!msg || typeof msg !== "object") return;
  switch (msg.t) {
    case "hello": {
      const room = String(msg.room || "").trim();
      if (!/^[A-Za-z0-9_-]{1,16}$/.test(room)) {
        sendText(c, { t: "err", code: "bad_room", msg: "联机号只能用 1-16 位字母、数字、下划线或短横线" });
        return;
      }
      c.name = String(msg.name || "司机").slice(0, 24);
      c.train = msg.train && typeof msg.train === "object" ? msg.train : {};
      c.line = String(c.train.line || "");
      const mine = c.line || "未知线路";
      const mineLabel = String(c.train.line_label || mine);
      const clash = [];
      for (const other of rooms.get(room) || []) {
        const theirs = String(other.line || "");
        if (theirs && c.line && theirs !== c.line) clash.push(other);
      }
      if (clash.length > 0) {
        const other = clash[0];
        sendText(c, {
          t: "err",
          code: "route_mismatch",
          msg:
            "线路不一致，进不去：房间里跑的是 " +
            String(other.train.line_label || other.line) +
            "，你现在是 " +
            mineLabel +
            "。换成同一线路、同一随机种子再来。",
        });
        log(`拒绝 ${c.name}：线路 ${mineLabel} ≠ ${String(other.train.line_label || other.line)}`);
        setTimeout(() => dropClient(c, "route mismatch"), 60);
        return;
      }
      joinRoom(c, room);
      log(`加入房间 ${room}：${c.name}#${c.id}（${c.socket.remoteAddress}）`);
      const peers = roomPeers(room, c.id);
      sendText(c, {
        t: "welcome",
        id: c.id,
        slot: c.slot,
        room,
        relay: { name: "JHRail voice relay", ver: 1 },
        peers,
      });
      broadcast(room, c.id, { t: "peer_join", peer: peerInfo(c) });
      break;
    }
    case "state": {
      c.state = msg;
      if (!c.room) return;
      broadcast(c.room, c.id, { t: "state", id: c.id, ...msg });
      break;
    }
    case "ping": {
      sendText(c, { t: "pong", ts: msg.ts });
      break;
    }
    case "bye": {
      dropClient(c, "bye");
      break;
    }
    default:
      break;
  }
}

function handleBinary(c, payload) {
  if (!c.room || payload.length < 1) return;
  const kind = payload[0];
  if (kind !== VOICE_OPCODE) return;
  const head = Buffer.alloc(3);
  head[0] = VOICE_OPCODE;
  head.writeUInt16BE(c.slot & 0xffff, 1);
  const frame = Buffer.concat([head, payload.subarray(1)]);
  const set = rooms.get(c.room);
  if (!set) return;
  const wsFrameBuf = wsFrame(0x2, frame);
  for (const other of set) {
    if (other.id === c.id) continue;
    if (!other.socket.writable) continue;
    try {
      other.socket.write(wsFrameBuf);
    } catch (e) {
      dropClient(other, "write error");
    }
  }
}

const server = http.createServer((req, res) => {
  res.writeHead(200, { "content-type": "text/plain; charset=utf-8" });
  res.end(
    "JHRail voice relay 正在运行。\n房间数: " +
      rooms.size +
      "\n客户端请使用 WebSocket 连接（ws:// 或 wss://）。\n"
  );
});

server.on("upgrade", (req, socket, head) => {
  const key = req.headers["sec-websocket-key"];
  if (!key) {
    socket.destroy();
    return;
  }
  const accept = crypto
    .createHash("sha1")
    .update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
    .digest("base64");
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
      "Upgrade: websocket\r\n" +
      "Connection: Upgrade\r\n" +
      "Sec-WebSocket-Accept: " +
      accept +
      "\r\n\r\n"
  );
  socket.setNoDelay(true);
  const c = {
    socket,
    id: (++idSeq).toString(36) + Math.floor(Math.random() * 1296).toString(36).padStart(2, "0"),
    slot: ++slotSeq & 0xffff,
    room: "",
    name: "司机",
    train: {},
    state: {},
    buf: head && head.length ? Buffer.from(head) : Buffer.alloc(0),
    frag: null,
    alive: true,
    closed: false,
  };
  socket.on("data", (chunk) => {
    if (c.closed) return;
    c.buf = Buffer.concat([c.buf, chunk]);
    parseFrames(c);
  });
  socket.on("error", () => dropClient(c, "socket error"));
  socket.on("close", () => dropClient(c, "socket close"));
  sendText(c, { t: "relay", name: "JHRail voice relay", ver: 1 });
  log(`连接进入：${c.socket.remoteAddress}:${c.socket.remotePort}`);
});

setInterval(() => {
  for (const set of rooms.values()) {
    for (const c of set) {
      if (!c.alive) {
        dropClient(c, "心跳超时");
        continue;
      }
      c.alive = false;
      try {
        c.socket.write(wsFrame(0x9, Buffer.alloc(0)));
      } catch (e) {
        dropClient(c, "ping error");
      }
    }
  }
}, 20000).unref?.();

server.listen(PORT, HOST, () => {
  const nets = os.networkInterfaces();
  log(`JHRail 中继已启动：ws://${HOST}:${PORT}`);
  for (const [name, list] of Object.entries(nets)) {
    for (const n of list || []) {
      if (n.family === "IPv4" && !n.internal) log(`  局域网地址 ${name}: ws://${n.address}:${PORT}`);
    }
  }
  log("公网部署：在防火墙/安全组放行该端口，或用 nginx/caddy 反代成 wss://域名/路径。");
});

process.on("SIGINT", () => {
  log("中继退出");
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 500);
});
