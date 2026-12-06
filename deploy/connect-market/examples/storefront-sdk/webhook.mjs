// Receives Connect Market webhooks on port 8787 and checks each signature.
import { createServer } from 'node:http'
import { verifyWebhookSignature } from '@spree/sdk/webhooks'

const port = 8787
const secret = process.env.CONNECT_MARKET_WEBHOOK_SECRET

if (!secret) {
  console.error('Set CONNECT_MARKET_WEBHOOK_SECRET (the secret of your webhook endpoint).')
  process.exit(1)
}

const server = createServer((req, res) => {
  if (req.method !== 'POST') {
    res.writeHead(405).end()
    return
  }

  const chunks = []
  req.on('data', (chunk) => chunks.push(chunk))
  req.on('end', () => {
    const rawBody = Buffer.concat(chunks).toString('utf8')
    const signature = req.headers['x-spree-webhook-signature']
    const timestamp = req.headers['x-spree-webhook-timestamp']

    if (
      typeof signature !== 'string' ||
      typeof timestamp !== 'string' ||
      !verifyWebhookSignature(rawBody, signature, timestamp, secret)
    ) {
      res.writeHead(400).end('invalid signature')
      return
    }

    const event = JSON.parse(rawBody)
    console.log('event', event.name, event.id)

    // Answer fast. Do slow work after the response, or queue it.
    res.writeHead(200).end()
  })
})

server.listen(port, () => {
  console.log(`Listening for webhooks on http://localhost:${port}`)
})
