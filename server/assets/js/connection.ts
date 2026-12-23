/* Code Created by: Zaki Amin Ahmad
 * December 23, 2026
 * connection.ts
 * Keeps the live connection to our server open and collects what it sends
 */

import { Socket } from "phoenix"
import { addUpdate, nothingYet } from "./live_data.ts"
import type { LiveData, Update } from "./live_data.ts"

// connects and runs onChange each time something changes
export function connect(onChange: (data: LiveData, connected: boolean) => void): void {
  // everything we know so far
  let data = nothingYet()
  // true while the connection is open
  let connected = false

  // connect to our own server, never to the TTC
  const socket = new Socket("/socket")

  // the connection opened, also after it dropped
  socket.onOpen(() => {
    // remember it
    connected = true
    // tell the page
    onChange(data, connected)
  })

  // the connection dropped, we keep the data and the ages keep growing
  socket.onClose(() => {
    // remember it
    connected = false
    // tell the page
    onChange(data, connected)
  })

  // the topic with all the live data
  const channel = socket.channel("live")

  // new data came in
  channel.on("update", (payload) => {
    // put it on top of what we have
    data = addUpdate(data, payload as Update, Date.now())
    // tell the page
    onChange(data, connected)
  })

  // start
  socket.connect()
  // join the topic, Phoenix joins again by itself after a drop
  channel.join()
}
