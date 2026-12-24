// Runs the maker's SDK for Grok Build for one chat, and nothing else of it. Selancar talks to this over lines of JSON, and
// the check in `grok_proof.rs` starts exactly the same.
//
// The list of tools is only a wish to the maker's service, so the locks are here: the agent gets an empty file system, Node
// itself allows no other program and no file outside the folder of this chat (`--permission`), and connections go only to
// the maker.
import fs from 'node:fs'
import Module, { syncBuiltinESMExports } from 'node:module'
import net from 'node:net'
import { createInterface } from 'node:readline'

const { SELANCAR_SDK: place, SELANCAR_KEY: key, SELANCAR_SERVICE: service } = process.env
delete process.env.SELANCAR_KEY

const isMaker = (host, port) => port === 443 && /(^|\.)cursor\.(sh|com)$/.test(host)
const connect = net.Socket.prototype.connect
net.Socket.prototype.connect = function (...args) {
  const first = Array.isArray(args[0]) ? args[0][0] : args[0]
  const to = first !== null && typeof first === 'object' ? first : { port: first, host: args[1] }
  const port = Number(to.port)
  if (!to.path && (service ? `${to.host}:${port}` === service : isMaker(String(to.host), port))) return connect.apply(this, args)
  process.nextTick(() => this.destroy(new Error('Selancar allows no connection to this address.')))
  return this
}

// What lies outside is as good as not there. The SDK looks for a Git folder all the way up.
const exists = fs.existsSync
fs.existsSync = (path) => {
  try {
    return exists(path)
  } catch {
    return false
  }
}
syncBuiltinESMExports()
// Its one native part reads shell commands, and there is no shell here.
const nothing = () =>
  new Proxy(function () {}, {
    get: (target, name) => (name === 'then' ? undefined : name in target ? target[name] : (target[name] = nothing())),
    apply: () => undefined,
    construct: () => ({}),
  })
Module._extensions['.node'] = (module) => {
  module.exports = nothing()
}

const write = process.stdout.write.bind(process.stdout)
const send = (value) => write(JSON.stringify(value) + '\n')
const tell = (method, params) => send({ method, params })
// Only our lines go there.
for (const name of ['log', 'info', 'debug', 'warn', 'error']) console[name] = () => {}

/** What went wrong, in few kinds. */
function problem(error) {
  const text = String(error?.message ?? error)
  const is = (pattern) => pattern.test(text)
  let kind = 'other'
  if (error?.name === 'AuthenticationError' || error?.status === 401 || is(/invalid user api key/i)) kind = 'signedOut'
  else if (error?.code === 'plan_required' || is(/\bmodel unavailable on\b/i)) kind = 'plan'
  else if (error?.name === 'RateLimitError' || error?.status === 429 || is(/usage limit|rate limit|out of usage/i)) kind = 'limit'
  else if (error?.name === 'NetworkError') kind = 'network'
  return { code: kind, message: text.slice(0, 500) }
}

/** Selancar answers these. */
const waiting = new Map()
let asked = 0
const callTool = (name, args, signal) =>
  new Promise((resolve, reject) => {
    const id = `tool-${++asked}`
    waiting.set(id, resolve)
    signal?.addEventListener('abort', () => {
      if (waiting.delete(id)) reject(new Error('Stopped'))
    })
    send({ id, method: 'tool', params: { name, args } })
  })

const customTools = (tools) =>
  Object.fromEntries(
    tools.map(({ name, description, schema }) => [
      name,
      {
        description,
        inputSchema: schema,
        execute: async (args, context) => {
          const { text, picture, isError } = await callTool(name, args, context?.signal)
          const content = [{ type: 'text', text }]
          if (picture) content.push({ type: 'image', data: picture.data, mimeType: picture.mime })
          return { content, isError: Boolean(isError) }
        },
      },
    ]),
  )

const { Agent, Cursor, emptyFs } = await import(place)
let agent
let run

/** What a model calls its effort, and whether it can be fast. Asked once, and only when the person chose one of them. */
let catalog
const parameters = async (id) => {
  catalog ??= Cursor.models.list({ apiKey: key }).catch(() => [])
  return (await catalog).find((model) => model.id === id)?.parameters ?? []
}

/** Auto needs to be told what to look for. */
async function choice({ model, effort, fast }) {
  if (!model || model === 'auto-smart') return { id: 'auto-smart', params: [{ id: 'optimize_for', value: 'balanced' }] }
  const known = effort || fast ? await parameters(model) : []
  const thinks = effort && known.find(({ id }) => id === 'effort' || id === 'reasoning')
  const params = []
  if (thinks) params.push({ id: thinks.id, value: effort })
  if (fast && known.some(({ id }) => id === 'fast')) params.push({ id: 'fast', value: 'true' })
  return params.length ? { id: model, params } : { id: model }
}

/** After a broken connection the agent may go over a finished answer again and again. Twice is enough. */
function watcher() {
  const work = new Set(['turn-ended', 'user-message-appended', 'tool-call-started', 'tool-call-completed', 'summary-completed'])
  let wrote = false
  let passes = 0
  return (type) => {
    if (type === 'step-started') {
      wrote = false
      if (passes >= 2) run?.cancel().catch(() => {})
    } else if (type === 'text-delta') wrote = true
    else if (type === 'step-completed') {
      if (wrote || passes) passes++
    } else if (work.has(type)) {
      wrote = false
      passes = 0
    }
  }
}

/** Runs the service made from a message that came too late for the one before. */
const later = []

/** Tells what one run writes and does, until it is over. */
async function follow(current) {
  for await (const message of current.stream()) {
    if (message.type === 'assistant') {
      for (const block of message.message.content) if (block.type === 'text' && block.text) tell('text', { text: block.text })
    } else if (message.type === 'thinking') tell('thinking', {})
    else if (message.type === 'tool_call' && message.status === 'running') {
      tell('call', { name: message.name, server: message.args?.providerIdentifier, tool: message.args?.toolName })
    } else if (message.type === 'summary') tell('shortened', {})
  }
  const { status, error } = await current.wait()
  if (status === 'error') throw error ?? new Error('Grok Build could not answer.')
  return status
}

const does = {
  /** The models of this sign-in, or null for a plan that has only Auto. */
  async models() {
    try {
      return await Cursor.models.list({ apiKey: key })
    } catch (error) {
      if (error?.code === 'plan_required') return null
      throw error
    }
  },
  /** The person signs in in the browser. The key goes to Selancar and into no file. */
  async signIn() {
    const { apiKey, apiKeyExpiresAtMs } = await Cursor.auth.login({
      store: null,
      apiKeyName: 'Selancar',
      openBrowser: (url) => tell('signIn', { url }),
    })
    return { key: apiKey, expiresAt: Math.floor(apiKeyExpiresAtMs / 1000) }
  },
  async start(options) {
    agent = await Agent.create({
      apiKey: key,
      model: await choice(options),
      // Calling a tool of ours and looking one up. Without an entry of this kind ours would go as well.
      tools: ['mcp_tool_call', 'get_mcp_tools_tool_call'],
      local: {
        cwd: process.cwd(),
        fs: emptyFs(),
        settingSources: [],
        loadParentRules: false,
        useHttp1ForAgent: true,
        customTools: customTools(options.tools),
      },
    })
    return {}
  },
  async say({ text, images, ...options }) {
    const seen = watcher()
    run = await agent.send(images?.length ? { text, images } : text, {
      model: await choice(options),
      onDelta: ({ update }) => seen(update.type),
    })
    try {
      let status
      while (run) {
        status = await follow(run)
        run = later.shift()
      }
      return { status }
    } finally {
      run = undefined
      later.length = 0
    }
  },
  /** Whether the AI gets the message by this. If not, Selancar sends it as the next one. */
  async steer({ text }) {
    const outcome = await run?.steer?.(text)
    // The service made a run of its own from it, which comes after this one.
    if (outcome?.run) later.push(outcome.run)
    return { taken: outcome === 'complete_delivered' || Boolean(outcome?.run) }
  },
  async stop() {
    await run?.cancel()
    return {}
  },
}

createInterface({ input: process.stdin })
  .on('line', async (line) => {
    const { id, method, params, result } = JSON.parse(line)
    if (!method) {
      waiting.get(id)?.(result)
      waiting.delete(id)
      return
    }
    try {
      send({ id, result: (await does[method](params ?? {})) ?? null })
    } catch (error) {
      send({ id, error: problem(error) })
    }
  })
  .on('close', () => process.exit(0))
tell('ready', {})
