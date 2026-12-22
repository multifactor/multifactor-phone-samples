// The server on Node: `npm start`. Its settings come from the environment
// (MULTIFACTOR_API_KEY, RETURN_URL, …; see README.md), and PORT (8787).

import { createServer, type IncomingMessage } from "node:http";
import { configFrom, handle } from "./app";

const config = configFrom(process.env);
const port = Number(process.env.PORT ?? 8787);
const host = process.env.HOST ?? "127.0.0.1";

/** A Node request as a fetch Request. */
async function toRequest(message: IncomingMessage): Promise<Request> {
  const chunks: Buffer[] = [];
  for await (const chunk of message) chunks.push(chunk as Buffer);
  const headers = new Headers();
  for (const [name, value] of Object.entries(message.headers))
    if (typeof value === "string") headers.set(name, value);
    else if (Array.isArray(value))
      for (const one of value) headers.append(name, one);
  const hasBody = message.method !== "GET" && message.method !== "HEAD";
  return new Request(
    `http://${message.headers.host ?? `${host}:${port}`}${message.url ?? "/"}`,
    {
      method: message.method,
      headers,
      body: hasBody ? Buffer.concat(chunks) : undefined,
    }
  );
}

createServer(async (message, reply) => {
  try {
    const response = await handle(await toRequest(message), config);
    reply.writeHead(response.status, Object.fromEntries(response.headers));
    reply.end(Buffer.from(await response.arrayBuffer()));
  } catch (error) {
    console.error(error);
    reply.writeHead(500, { "content-type": "text/plain" });
    reply.end("Something went wrong.");
  }
}).listen(port, host, () => {
  console.log(`The phone samples' server is on http://${host}:${port}`);
  if (!config.apiKey)
    console.warn(
      "No MULTIFACTOR_API_KEY: POST /portal and POST /confirm will answer missing_api_key."
    );
});
