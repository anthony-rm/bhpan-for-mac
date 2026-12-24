import Foundation

enum DownloadTaskError: Error {
    case badResponse
    case httpStatus(Int)
}

/// Streams one HTTP download into a partial file, resuming with `Range` when the server
/// answers 206. Reports byte progress and turns an HTTP failure status into a typed error
/// so the caller can decide whether to retry.
final class DownloadTaskRunner: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let partialURL: URL
    private let existingBytes: Int64
    private let expectedTotal: Int64
    private let configuration: URLSessionConfiguration
    private let progress: (@Sendable (Int64, Int64) -> Void)?

    private let lock = NSLock()
    private var handle: FileHandle?
    private var offset: Int64 = 0
    private var statusCode: Int = 0
    private var responseRejected = false
    private var contentTotal: Int64 = -1
    private var lastReport: TimeInterval = 0
    private var continuation: CheckedContinuation<Int64, Error>?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var finished = false

    init(partialURL: URL, existingBytes: Int64, expectedTotal: Int64,
         configuration: URLSessionConfiguration, progress: (@Sendable (Int64, Int64) -> Void)?) {
        self.partialURL = partialURL
        self.existingBytes = existingBytes
        self.expectedTotal = expectedTotal
        self.configuration = configuration
        self.progress = progress
    }

    static func run(url: URL, partialURL: URL, existingBytes: Int64, expectedTotal: Int64,
                    configuration: URLSessionConfiguration,
                    progress: (@Sendable (Int64, Int64) -> Void)?) async throws -> Int64 {
        let runner = DownloadTaskRunner(partialURL: partialURL, existingBytes: existingBytes,
                                        expectedTotal: expectedTotal, configuration: configuration, progress: progress)
        return try await runner.start(url: url)
    }

    private func start(url: URL) async throws -> Int64 {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int64, Error>) in
                lock.lock()
                self.continuation = continuation
                lock.unlock()
                let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                var request = URLRequest(url: url)
                request.timeoutInterval = 60
                if existingBytes > 0 {
                    request.setValue("bytes=\(existingBytes)-", forHTTPHeaderField: "Range")
                }
                let task = session.dataTask(with: request)
                lock.lock()
                self.session = session
                self.task = task
                lock.unlock()
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        }, onCancel: { [weak self] in
            self?.cancel()
        })
    }

    private func cancel() {
        lock.lock()
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    private static func responseTotal(_ response: HTTPURLResponse, existingBytes: Int64) -> Int64 {
        if let range = response.value(forHTTPHeaderField: "Content-Range"),
           let slash = range.lastIndex(of: "/"),
           let total = Int64(range[range.index(after: slash)...].trimmingCharacters(in: .whitespaces)) {
            return total
        }
        if let length = response.value(forHTTPHeaderField: "Content-Length"), let bytes = Int64(length) {
            return response.statusCode == 206 ? existingBytes + bytes : bytes
        }
        return -1
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            statusCode = -1
            completionHandler(.cancel)
            return
        }
        statusCode = http.statusCode
        contentTotal = Self.responseTotal(http, existingBytes: existingBytes)
        if http.statusCode == 206, existingBytes > 0, FileManager.default.fileExists(atPath: partialURL.path) {
            let handle = try? FileHandle(forWritingTo: partialURL)
            _ = try? handle?.seekToEndOfFile()
            self.handle = handle
            offset = existingBytes
            if handle == nil { responseRejected = true }
            completionHandler(handle == nil ? .cancel : .allow)
            return
        }
        if http.statusCode == 200 {
            FileManager.default.createFile(atPath: partialURL.path, contents: nil)
            handle = try? FileHandle(forWritingTo: partialURL)
            offset = 0
            if handle == nil { responseRejected = true }
            completionHandler(handle == nil ? .cancel : .allow)
            return
        }
        responseRejected = true
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let handle else { return }
        do {
            try handle.write(contentsOf: data)
        } catch {
            task?.cancel()
            return
        }
        offset += Int64(data.count)
        let now = Date().timeIntervalSince1970
        if now - lastReport >= 0.5 {
            lastReport = now
            let total = contentTotal > 0 ? contentTotal : expectedTotal
            progress?(offset, total)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        let sessionToInvalidate = self.session
        self.session = nil
        lock.unlock()
        try? handle?.close()
        handle = nil
        sessionToInvalidate?.finishTasksAndInvalidate()

        func finish(_ result: Result<Int64, Error>) {
            continuation?.resume(with: result)
        }

        if statusCode >= 400 {
            finish(.failure(DownloadTaskError.httpStatus(statusCode)))
            return
        }
        if statusCode == -1 {
            finish(.failure(DownloadTaskError.badResponse))
            return
        }
        if let error {
                if let urlError = error as? URLError, urlError.code == .cancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
            return
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: partialURL.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value {
            finish(.success(size))
        } else {
            finish(.success(offset))
        }
    }
}
