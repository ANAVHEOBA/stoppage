#!/usr/bin/env node

import http from "node:http";

const projectId = process.env.PARTICLE_PROJECT_ID;
const serverKey = process.env.PARTICLE_SERVER_KEY;
const chainIdRaw = process.env.PARTICLE_CHAIN_ID ?? "195";
const upstreamUrl = process.env.PARTICLE_RPC_BASE_URL ?? "https://rpc.particle.network/evm-chain";
const host = process.env.PARTICLE_PROXY_HOST ?? "127.0.0.1";
const port = Number(process.env.PARTICLE_PROXY_PORT ?? "8547");

if (!projectId || !serverKey) {
  console.error("Missing PARTICLE_PROJECT_ID or PARTICLE_SERVER_KEY.");
  process.exit(1);
}

const chainId = Number(chainIdRaw);
if (!Number.isInteger(chainId) || chainId <= 0) {
  console.error(`Invalid PARTICLE_CHAIN_ID: ${chainIdRaw}`);
  process.exit(1);
}

const authorization = `Basic ${Buffer.from(`${projectId}:${serverKey}`).toString("base64")}`;

function injectChainId(payload) {
  if (Array.isArray(payload)) {
    return payload.map(injectChainId);
  }

  if (payload && typeof payload === "object" && payload.chainId == null) {
    return { ...payload, chainId };
  }

  return payload;
}

function writeJson(res, statusCode, body) {
  res.writeHead(statusCode, { "content-type": "application/json" });
  res.end(JSON.stringify(body));
}

const server = http.createServer(async (req, res) => {
  if (req.method === "GET") {
    writeJson(res, 200, {
      ok: true,
      upstreamUrl,
      chainId,
    });
    return;
  }

  if (req.method !== "POST") {
    writeJson(res, 405, {
      error: "method_not_allowed",
    });
    return;
  }

  let body = "";
  req.on("data", (chunk) => {
    body += chunk;
  });

  req.on("end", async () => {
    try {
      const parsed = JSON.parse(body || "{}");
      const payload = injectChainId(parsed);

      const upstream = await fetch(upstreamUrl, {
        method: "POST",
        headers: {
          authorization,
          "content-type": "application/json",
        },
        body: JSON.stringify(payload),
      });

      const responseText = await upstream.text();
      res.writeHead(upstream.status, {
        "content-type": upstream.headers.get("content-type") ?? "application/json",
      });
      res.end(responseText);
    } catch (error) {
      writeJson(res, 500, {
        error: "particle_proxy_error",
        message: error instanceof Error ? error.message : String(error),
      });
    }
  });
});

server.listen(port, host, () => {
  console.error(`Particle RPC proxy listening on http://${host}:${port} for chainId ${chainId}`);
});
