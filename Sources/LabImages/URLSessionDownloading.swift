// URLSessionDownloading.swift
//
// The real network for ImageFetcher: URLSession, with download progress.

import Foundation
import Synchronization

public struct URLSessionDownloading: Downloading {
    public init() {}

    public func text(_ url: URL) async throws -> String {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(from: url)
        } catch {
            throw ImageFetcher.Failure.network(url, error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ImageFetcher.Failure.http(url, http.statusCode)
        }
        return String(decoding: data, as: UTF8.self)
    }

    public func file(_ url: URL, to destination: URL, progress: @escaping @Sendable (Int64, Int64?) -> Void)
        async throws
    {
        try await FileDownloader.download(url, to: destination, progress: progress)
    }

    public func size(_ url: URL) async throws -> Int64? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
            let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
            http.expectedContentLength > 0
        else { return nil }
        return http.expectedContentLength
    }
}

/// One file download with progress, through a URLSession download task.
final class FileDownloader: NSObject, URLSessionDownloadDelegate, Sendable {
    private struct State {
        var continuation: CheckedContinuation<Void, Error>?
        var failure: Error?
    }

    private let state = Mutex(State())
    private let url: URL
    private let destination: URL
    private let progress: @Sendable (Int64, Int64?) -> Void

    private init(url: URL, destination: URL, progress: @escaping @Sendable (Int64, Int64?) -> Void) {
        self.url = url
        self.destination = destination
        self.progress = progress
    }

    static func download(
        _ url: URL,
        to destination: URL,
        progress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws {
        let delegate = FileDownloader(url: url, destination: destination, progress: progress)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                delegate.state.withLock { $0.continuation = continuation }
                session.downloadTask(with: url).resume()
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        progress(totalBytesWritten, totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil)
    }

    /// The temporary file is deleted when this returns, so it is moved here.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            state.withLock { $0.failure = ImageFetcher.Failure.http(url, http.statusCode) }
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            state.withLock { $0.failure = error }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, failure) = state.withLock { state in
            let taken = state.continuation
            state.continuation = nil
            return (taken, state.failure)
        }
        if let error {
            continuation?.resume(throwing: ImageFetcher.Failure.network(url, error.localizedDescription))
        } else if let failure {
            continuation?.resume(throwing: failure)
        } else {
            continuation?.resume()
        }
    }
}
