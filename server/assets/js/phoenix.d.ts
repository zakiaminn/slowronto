/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * phoenix.d.ts
 * Tells TypeScript about the parts of the Phoenix library we use, because it does not come with types
 */

declare module "phoenix" {
  // one topic we can listen to
  export interface Channel {
    // runs our code when a message with this name arrives
    on(event: string, callback: (payload: unknown) => void): void
    // asks the server to let us in
    join(): void
  }

  // the connection to the server
  export class Socket {
    // where to connect
    constructor(path: string)
    // start connecting, it tries again by itself when it drops
    connect(): void
    // runs our code when the connection opens
    onOpen(callback: () => void): void
    // runs our code when the connection drops
    onClose(callback: () => void): void
    // picks a topic
    channel(topic: string): Channel
  }
}
