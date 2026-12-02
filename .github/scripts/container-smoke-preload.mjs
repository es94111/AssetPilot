import { Server } from "node:http";

// CI injects this file into the disposable container to exercise an active
// connection on Next.js's actual HTTP server during shutdown.
const emit = Server.prototype.emit;

Server.prototype.emit = function (event, ...args) {
  if (event === "request" && args[0].url === "/__assetpilot_smoke_shutdown") {
    const [, response] = args;
    response.writeHead(200, { "Content-Type": "text/plain" });
    response.write("started\n");
    setTimeout(() => response.end("completed\n"), 3500);
    return true;
  }
  return emit.call(this, event, ...args);
};
