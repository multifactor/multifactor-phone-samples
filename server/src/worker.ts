// The server as a Cloudflare Worker: `npx wrangler deploy`. Its settings
// are the Worker's variables, and MULTIFACTOR_API_KEY a secret of its own
// (`npx wrangler secret put MULTIFACTOR_API_KEY`).

import { configFrom, handle } from "./app";

const worker = {
  fetch(request: Request, env: Record<string, unknown>): Promise<Response> {
    return handle(request, configFrom(env));
  },
};

export default worker;
