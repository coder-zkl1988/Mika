/** Opt-in QA test only. Run with node --import tsx/esm from the matching desktop checkout. */
import { mkdtemp, rm } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { tmpdir } from 'node:os'
import { spawn } from 'node:child_process'
import { createInterface } from 'node:readline'
import { pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'

if (process.argv[2] !== '--test-board' || process.argv.length !== 5) {
  throw new Error('Use --test-board <MLX Python executable> <local model folder> in the trusted desktop checkout.')
}
const source = path => import(pathToFileURL(resolve(path)).href)
const { startEnterpriseDesktop } = await source('apps/desktop/src/enterprise/enterprise-desktop.ts')
const { IPhoneControl } = await source('apps/desktop/src/iphone-control.ts')
const { launchIPhoneBridge } = await source('apps/desktop/src/iphone-bridge.ts')
const { usbIPhoneTool } = await source('packages/enterprise/desktop-enterprise/src/iphone-tool.js')
const data = await mkdtemp(join(tmpdir(), 'mika-iphone-ml-'))
const python = spawn(resolve(process.argv[3]), ['-B', '-u', join(import.meta.dirname, 'mlx_decider.py'), resolve(process.argv[4])], {
  stdio: ['pipe', 'pipe', 'ignore'], env: { PATH: '/usr/bin:/bin:/usr/sbin:/sbin', HOME: process.env.HOME,
    LANG: 'en_US.UTF-8', HF_HUB_OFFLINE: '1', TOKENIZERS_PARALLELISM: 'false' },
})
const lines = createInterface({ input: python.stdout })[Symbol.asyncIterator]()
const goal = '在 USB iPhone 的单机清单里，点击一次 Test tap，然后上滑列表以看到后面的行，再点输入框，输入“你好”，确认输入成功后停止。不提交。'
const approvals = []
// This test broker is a separate process-local instance with no workspace data. Approve only the exact test goal and input.
const control = new IPhoneControl(() => launchIPhoneBridge(join(import.meta.dirname, 'bridge.py')), async request => {
  if (request.target !== 'board') return false
  if (request.action === 'start' && request.goal === goal || request.action === 'type' && request.goal === '你好') {
    approvals.push(request.action)
    return true
  }
  return false
})
let runtime
const deadline = setTimeout(() => { python.kill('SIGTERM'); control.revoke() }, 180000)
try {
  assert.equal((await lines.next()).value, 'ready')
  runtime = await startEnterpriseDesktop({ usbIPhone: control, userDataPath: data, allowInsecureLoopback: false,
    safeStorage: { isEncryptionAvailable: () => false, encryptString: () => Buffer.alloc(0), decryptString: () => '' },
    fetchImpl: async () => { throw Error('No platform calls in this test') },
  })
  const env = runtime.harnessEnvironment()
  const tool = usbIPhoneTool(async (body, signal) => {
    const response = await fetch(new URL('/v1/paired-phone', env.DSH_DESKTOP_ENTERPRISE_BROKER_URL), {
      headers: { authorization: 'Bearer ' + env.DSH_DESKTOP_ENTERPRISE_BROKER_CAPABILITY, 'content-type': 'application/json' },
      method: 'POST', body: JSON.stringify(body), signal,
    })
    assert.equal(response.status, 200)
    return response.json()
  })
  const context = { agent: { session: { id: 'board-qa', header: { delegationDepth: 0 } } }, signal: AbortSignal.timeout(170000) }
  async function call(args) {
    const started = Date.now()
    const value = JSON.parse((await tool.execute(args, context)).result)
    console.log(args.action, value.status, Date.now() - started, 'ms')
    return value
  }
  await control.connect()
  const info = await call({ action: 'device' })
  assert.equal(info.status, 'ready')
  assert.ok(info.targets.includes('board'))
  const device = info.device
  let current = await call({ action: 'start', device, target: 'board', text: goal })
  assert.equal(current.status, 'observed')
  const handle = current.handle
  const completed = []
  let stopped = false
  for (let i = 0; i < 8; i++) {
    assert.equal(current.target, 'board')
    const controls = current.controls.filter(item => !item.label.startsWith('Row ') || item.id === 'e5')
    const state = { goal, completed, visual_feedback: controls.filter(item => item.role === 'text').map(item => item.label),
      typed_and_verified: current.textMatched === true, choices: [...current.choices, { action: 'read' }, { action: 'stop' }] }
    python.stdin.write(JSON.stringify(state) + '\n')
    const answer = JSON.parse((await lines.next()).value).text.trim()
    const plan = JSON.parse(answer.replace(/^\x60{3}(?:json)?\s*/u, '').replace(/\s*\x60{3}$/u, ''))
    assert.ok(['read', 'tap', 'type', 'scroll', 'stop'].includes(plan.action))
    if (plan.action === 'type') assert.ok(plan.text === '你好')
    const next = await call({ action: plan.action, device, handle, frame: current.frame,
      ...(plan.element ? { element: plan.element } : {}), ...(plan.text ? { text: plan.text } : {}),
      ...(plan.direction ? { direction: plan.direction } : {}) })
    if (plan.action === 'stop') {
      assert.equal(next.status, 'stopped')
      assert.equal(current.textMatched, true)
      assert.deepEqual(approvals, ['start', 'type'])
      assert.ok(current.controls.some(item => item.label === 'TAP 1   LIST 1   MATCH'))
      stopped = true
      break
    }
    assert.equal(next.status, 'observed')
    assert.ok(current.frame !== next.frame)
    completed.push(plan.action + ' ' + (controls.find(item => item.id === plan.element)?.label ?? ''))
    current = next
  }
  assert.ok(stopped)
  console.log('PASS local model, desktop tool and broker, USB XCTest, verified board readback and stop')
} catch (error) {
  console.error('QA stopped without retry', error.name)
  process.exitCode = 1
} finally {
  clearTimeout(deadline)
  python.stdin.end()
  python.kill('SIGTERM')
  if (runtime) await runtime.stop()
  else await control.dispose()
  await rm(data, { recursive: true, force: true })
}
