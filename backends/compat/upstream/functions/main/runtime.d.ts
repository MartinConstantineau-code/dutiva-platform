interface HeapStatistics {
  usedHeapSize: number
  externalMemory: number
}

interface RuntimeMetrics {
  mainWorkerHeapStats: HeapStatistics
  eventWorkerHeapStats?: HeapStatistics
  activeUserWorkersCount: number
  retiredUserWorkersCount: number
  receivedRequestsCount: number
  handledRequestsCount: number
}

interface EdgeUserWorker {
  key: string
  fetch(request: Request): Promise<Response>
}

interface EdgeUserWorkerCreateOptions {
  servicePath: string
  memoryLimitMb: number
  workerTimeoutMs: number
  context?: unknown
  noModuleCache?: boolean
  importMapPath?: string
  envVars?: [string, string][]
}

declare namespace EdgeRuntime {
  const userWorkers: {
    create(options: EdgeUserWorkerCreateOptions): Promise<EdgeUserWorker>
    tryCleanupIdleWorkers(timeoutMs: number): Promise<number>
  }
  function applySupabaseTag(source: Request, target: Request): void
  function miCollect(): void
  function getRuntimeMetrics(): Promise<RuntimeMetrics>
}

declare namespace Deno {
  namespace errors {
    const InvalidWorkerCreation: ErrorConstructor
    const WorkerResourceExhausted: ErrorConstructor | undefined
    const WorkerRequestCancelled: ErrorConstructor
    const WorkerUnavailable: ErrorConstructor | undefined
    const WorkerReclaimed: ErrorConstructor | undefined
    const WorkerRequestIdleTimeout: ErrorConstructor
    const InvalidWorkerResponse: ErrorConstructor
    const WorkerAlreadyRetired: ErrorConstructor
  }
}
