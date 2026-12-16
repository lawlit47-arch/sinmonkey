#!/usr/bin/env node
// Telegram bridge - sends messages via Sparkle proxy (127.0.0.1:7890)
// Usage: node telegram_bridge.js <message>
// Usage: node telegram_bridge.js --poll  (long-poll for incoming messages)

const http = require("node:http");

const BOT_TOKEN = process.env.TELEGRAM_BOT_TOKEN;
const CHAT_ID = process.env.TELEGRAM_CHAT_ID;
const PROXY_HOST = "127.0.0.1";
const PROXY_PORT = 7890;

function validateConfig() {
  const missing = [];
  if (!BOT_TOKEN) {
    missing.push("TELEGRAM_BOT_TOKEN");
  }
  if (!CHAT_ID) {
    missing.push("TELEGRAM_CHAT_ID");
  }
  if (missing.length > 0) {
    console.error(`Missing required environment variables: ${missing.join(", ")}`);
    return false;
  }
  return true;
}

function requestViaProxy(method, apiPath, body) {
  return new Promise((resolve, reject) => {
    const options = {
      host: PROXY_HOST,
      port: PROXY_PORT,
      method,
      path: `https://api.telegram.org${apiPath}`,
      headers: {
        Host: "api.telegram.org",
        "Content-Type": "application/json",
      },
      timeout: 30000,
    };

    const req = http.request(options, (res) => {
      const chunks = [];
      res.on("data", (c) => chunks.push(c));
      res.on("end", () => {
        const raw = Buffer.concat(chunks).toString("utf8");
        try {
          resolve(JSON.parse(raw));
        } catch {
          resolve({ ok: false, raw });
        }
      });
    });

    req.on("error", reject);
    req.on("timeout", () => {
      req.destroy();
      reject(new Error("timeout"));
    });

    if (body) {
      req.write(JSON.stringify(body));
    }
    req.end();
  });
}

async function sendMessage(text) {
  return requestViaProxy("POST", `/bot${BOT_TOKEN}/sendMessage`, {
    chat_id: CHAT_ID,
    text,
  });
}

async function getUpdates(offset) {
  const params = offset ? `?offset=${offset}&timeout=10` : "?timeout=10";
  return requestViaProxy("GET", `/bot${BOT_TOKEN}/getUpdates${params}`);
}

async function main() {
  const args = process.argv.slice(2);

  if (args.length === 0) {
    console.log("Usage:");
    console.log("  node telegram_bridge.js <message>    Send a message");
    console.log("  node telegram_bridge.js --poll       Listen for incoming messages");
    return;
  }

  if (!validateConfig()) {
    process.exitCode = 1;
    return;
  }

  if (args[0] === "--poll") {
    // Long-poll mode: continuously check for new messages
    console.log("Polling for messages...");
    let offset = 0;
    while (true) {
      try {
        const res = await getUpdates(offset);
        if (res.ok && res.result.length > 0) {
          for (const update of res.result) {
            offset = update.update_id + 1;
            if (update.message) {
              const msg = update.message;
              console.log(`[${msg.from.first_name}] ${msg.text}`);
            }
          }
        }
      } catch (e) {
        console.error("Poll error:", e.message);
        await new Promise((r) => setTimeout(r, 3000));
      }
    }
  } else if (args.length > 0) {
    // Send mode
    const text = args.join(" ");
    const res = await sendMessage(text);
    if (res.ok) {
      console.log("OK sent msg_id=" + res.result.message_id);
    } else {
      console.error("FAIL", JSON.stringify(res));
      process.exit(1);
    }
  }
}

main();
