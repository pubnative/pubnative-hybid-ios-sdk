//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
import UIKit
@testable import HyBid

// Serves stubbed HTTP responses to HyBidImageLoader, so the call sites can be tested without the network.
final class HyBidImageLoaderStubURLProtocol: URLProtocol {

    enum Stub {
        case response(statusCode: Int, data: Data)
        case failure(URLError.Code)
    }

    nonisolated(unsafe) static var stubs: [URL: Stub] = [:]

    override class func canInit(with request: URLRequest) -> Bool { ["http", "https"].contains(request.url?.scheme) }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let stub = Self.stubs[url] else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        switch stub {
        case .response(let statusCode, let data):
            let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    override func stopLoading() {}
}

final class HyBidImageLoaderTests: XCTestCase {

    private var temporaryFileURLs: [URL] = []
    private let imageURL = URL(string: "https://example.invalid/image.png")!

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HyBidImageLoaderStubURLProtocol.self]
        HyBidImageLoader.sessionConfiguration = configuration
    }

    override func tearDown() {
        HyBidImageLoader.sessionConfiguration = .default
        HyBidImageLoaderStubURLProtocol.stubs = [:]
        temporaryFileURLs.forEach { try? FileManager.default.removeItem(at: $0) }
        temporaryFileURLs = []
        super.tearDown()
    }

    private func stub(_ stub: HyBidImageLoaderStubURLProtocol.Stub) {
        HyBidImageLoaderStubURLProtocol.stubs[imageURL] = stub
    }

    private func pngData(pixelSize: CGSize) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
        return renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: pixelSize))
        }
    }

    private func temporaryFile(with data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try data.write(to: url)
        temporaryFileURLs.append(url)
        return url
    }

    // MARK: - downsampledImage

    func test_downsampledImage_smallImage_shouldKeepItsSize() throws {
        let image = try XCTUnwrap(HyBidImageLoader.downsampledImage(with: pngData(pixelSize: CGSize(width: 45, height: 45)), maximumPixelSize: 360))
        XCTAssertEqual(image.cgImage?.width, 45)
        XCTAssertEqual(image.cgImage?.height, 45)
    }

    func test_downsampledImage_largeImage_shouldBeScaledDownKeepingAspectRatio() throws {
        let image = try XCTUnwrap(HyBidImageLoader.downsampledImage(with: pngData(pixelSize: CGSize(width: 2000, height: 1000)), maximumPixelSize: 500))
        XCTAssertEqual(image.cgImage?.width, 500)
        XCTAssertEqual(image.cgImage?.height, 250)
    }

    func test_downsampledImage_oversizedImage_shouldBeRejected() {
        XCTAssertNil(HyBidImageLoader.downsampledImage(with: pngData(pixelSize: CGSize(width: 4097, height: 4097)), maximumPixelSize: 360))
    }

    func test_downsampledImage_invalidData_shouldReturnNil() {
        XCTAssertNil(HyBidImageLoader.downsampledImage(with: Data("not an image".utf8), maximumPixelSize: 360))
        XCTAssertNil(HyBidImageLoader.downsampledImage(with: Data(), maximumPixelSize: 360))
    }

    // MARK: - isSupportedImage

    func test_isSupportedImage() {
        XCTAssertTrue(HyBidImageLoader.isSupportedImage(pngData(pixelSize: CGSize(width: 320, height: 480))))
        XCTAssertFalse(HyBidImageLoader.isSupportedImage(pngData(pixelSize: CGSize(width: 4097, height: 4097))))
        XCTAssertFalse(HyBidImageLoader.isSupportedImage(Data("not an image".utf8)))
        XCTAssertFalse(HyBidImageLoader.isSupportedImage(Data()))
    }

    // MARK: - downloadData

    func test_downloadData_underByteLimit_shouldReturnTheData() throws {
        let data = pngData(pixelSize: CGSize(width: 45, height: 45))
        let url = try temporaryFile(with: data)
        let expectation = expectation(description: "download")
        HyBidImageLoader.downloadData(from: url, maximumByteCount: data.count) { receivedData, _, error in
            XCTAssertNil(error)
            XCTAssertEqual(receivedData, data)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func test_downloadData_overByteLimit_shouldFailWithoutData() throws {
        let url = try temporaryFile(with: Data(count: 2 * 1024 * 1024))
        let expectation = expectation(description: "download")
        HyBidImageLoader.downloadData(from: url, maximumByteCount: HyBidImageLoader.iconMaximumByteCount) { receivedData, _, error in
            XCTAssertNil(receivedData)
            XCTAssertNotNil(error)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    // MARK: - HyBidLimitedDataTaskDelegate

    // A response with no Content-Length (e.g. ci_endless) is only stopped by the received-bytes check.
    // The task is never resumed, so nothing goes to the network.
    func test_limitedDataTaskDelegate_unknownLengthOverByteLimit_shouldCancelAndFailOnce() {
        let url = URL(string: "https://example.invalid/icon.png")!
        let task = URLSession.shared.dataTask(with: url)
        var completionCount = 0
        var receivedData: Data?
        var receivedError: NSError?
        let delegate = HyBidLimitedDataTaskDelegate(maximumByteCount: HyBidImageLoader.iconMaximumByteCount) { data, _, error in
            completionCount += 1
            receivedData = data
            receivedError = error as NSError?
        }

        let response = URLResponse(url: url, mimeType: "image/png", expectedContentLength: -1, textEncodingName: nil)
        var disposition: URLSession.ResponseDisposition?
        delegate.urlSession(URLSession.shared, dataTask: task, didReceive: response) { disposition = $0 }
        XCTAssertEqual(disposition, .allow)

        let chunk = Data(count: 64 * 1024)
        var sentByteCount = 0
        while sentByteCount <= HyBidImageLoader.iconMaximumByteCount {
            XCTAssertEqual(task.state, .suspended, "cancelled before the limit was reached")
            delegate.urlSession(URLSession.shared, dataTask: task, didReceive: chunk)
            sentByteCount += chunk.count
        }
        // cancel() moves the task to .canceling and the session then completes it on its own queue, so either state shows the cancel.
        XCTAssertTrue([.canceling, .completed].contains(task.state), "\(task.state.rawValue)")

        // More data after the cancel is ignored, and the completion is only called once.
        delegate.urlSession(URLSession.shared, dataTask: task, didReceive: chunk)
        let cancelError = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        delegate.urlSession(URLSession.shared, task: task, didCompleteWithError: cancelError)
        delegate.urlSession(URLSession.shared, task: task, didCompleteWithError: cancelError)

        XCTAssertEqual(completionCount, 1)
        XCTAssertNil(receivedData)
        XCTAssertEqual(receivedError?.domain, "HyBidImageLoaderError")
        XCTAssertEqual(receivedError?.code, 1)
    }

    func test_limitedDataTaskDelegate_unknownLengthUnderByteLimit_shouldReturnTheData() {
        let url = URL(string: "https://example.invalid/icon.png")!
        let task = URLSession.shared.dataTask(with: url)
        var receivedData: Data?
        var receivedError: Error?
        let delegate = HyBidLimitedDataTaskDelegate(maximumByteCount: 1024) { data, _, error in
            receivedData = data
            receivedError = error
        }

        delegate.urlSession(URLSession.shared, dataTask: task, didReceive: URLResponse(url: url, mimeType: "image/png", expectedContentLength: -1, textEncodingName: nil)) { _ in }
        delegate.urlSession(URLSession.shared, dataTask: task, didReceive: Data(count: 512))
        delegate.urlSession(URLSession.shared, dataTask: task, didReceive: Data(count: 512))
        delegate.urlSession(URLSession.shared, task: task, didCompleteWithError: nil)

        XCTAssertEqual(task.state, .suspended)
        XCTAssertNil(receivedError)
        XCTAssertEqual(receivedData?.count, 1024)
    }

    func test_limitedDataTaskDelegate_networkError_shouldReturnTheError() {
        let task = URLSession.shared.dataTask(with: imageURL)
        var receivedData: Data?
        var receivedError: URLError?
        let delegate = HyBidLimitedDataTaskDelegate(maximumByteCount: 1024) { data, _, error in
            receivedData = data
            receivedError = error as? URLError
        }

        delegate.urlSession(URLSession.shared, dataTask: task, didReceive: Data(count: 512))
        delegate.urlSession(URLSession.shared, task: task, didCompleteWithError: URLError(.networkConnectionLost))

        XCTAssertNil(receivedData)
        XCTAssertEqual(receivedError?.code, .networkConnectionLost)
    }

    // MARK: - loadImage

    func test_loadImage_shouldDownsampleTheImage() throws {
        let url = try temporaryFile(with: pngData(pixelSize: CGSize(width: 1000, height: 1000)))
        let expectation = expectation(description: "load")
        HyBidImageLoader.loadImage(from: url, maximumByteCount: HyBidImageLoader.imageMaximumByteCount, maximumPixelSize: 186) { image, error in
            XCTAssertNil(error)
            XCTAssertEqual(image?.cgImage?.width, 186)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func test_loadImage_oversizedImage_shouldFail() throws {
        let url = try temporaryFile(with: pngData(pixelSize: CGSize(width: 4097, height: 4097)))
        let expectation = expectation(description: "load")
        HyBidImageLoader.loadImage(from: url, maximumByteCount: HyBidImageLoader.imageMaximumByteCount, maximumPixelSize: 186) { image, error in
            XCTAssertNil(image)
            XCTAssertNotNil(error)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func test_loadImage_networkError_shouldFail() {
        stub(.failure(.notConnectedToInternet))
        let expectation = expectation(description: "load")
        HyBidImageLoader.loadImage(from: imageURL, maximumByteCount: HyBidImageLoader.iconMaximumByteCount, maximumPixelSize: 186) { image, error in
            XCTAssertNil(image)
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func test_loadImage_invalidImage_shouldFail() {
        stub(.response(statusCode: 200, data: Data("not an image".utf8)))
        let expectation = expectation(description: "load")
        HyBidImageLoader.loadImage(from: imageURL, maximumByteCount: HyBidImageLoader.iconMaximumByteCount, maximumPixelSize: 186) { image, error in
            XCTAssertNil(image)
            XCTAssertEqual((error as NSError?)?.domain, "HyBidImageLoaderError")
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    // MARK: - Content info icon

    func test_contentInfoIconDownload_shouldReturnTheData() {
        let data = pngData(pixelSize: CGSize(width: 45, height: 45))
        stub(.response(statusCode: 200, data: data))
        let expectation = expectation(description: "download")
        HyBidContentInfoView().downloadImage(with: imageURL) { succeeded, receivedData in
            XCTAssertTrue(succeeded)
            XCTAssertEqual(receivedData, data)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    func test_contentInfoIconDownload_networkError_shouldFail() {
        stub(.failure(.notConnectedToInternet))
        let expectation = expectation(description: "download")
        HyBidContentInfoView().downloadImage(with: imageURL) { succeeded, receivedData in
            XCTAssertFalse(succeeded)
            XCTAssertNil(receivedData)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
    }

    // MARK: - End card image

    private func downloadEndCardImage(from url: URL?) -> (succeeded: Bool, image: UIImage?) {
        var result: (Bool, UIImage?) = (false, nil)
        let expectation = expectation(description: "download")
        HyBidEndCardView(frame: .zero).downloadImage(with: url) { succeeded, image in
            result = (succeeded, image)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
        return result
    }

    func test_endCardImageDownload_shouldDownsampleToScreenSize() {
        stub(.response(statusCode: 200, data: pngData(pixelSize: CGSize(width: 4000, height: 4000))))
        let result = downloadEndCardImage(from: imageURL)

        let screenSize = UIScreen.main.bounds.size
        let maximumPixelSize = Int(max(screenSize.width, screenSize.height) * UIScreen.main.scale)
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.image?.cgImage?.width, min(maximumPixelSize, 4000))
    }

    func test_endCardImageDownload_failures_shouldNotReturnAnImage() {
        XCTAssertFalse(downloadEndCardImage(from: nil).succeeded)

        stub(.response(statusCode: 200, data: Data("not an image".utf8)))
        XCTAssertFalse(downloadEndCardImage(from: imageURL).succeeded)

        stub(.failure(.notConnectedToInternet))
        let result = downloadEndCardImage(from: imageURL)
        XCTAssertFalse(result.succeeded)
        XCTAssertNil(result.image)
    }

    // MARK: - End card check

    private func verifyEndCardImage(at urlString: String) -> Bool {
        var isAvailable: Bool?
        let expectation = expectation(description: "verify")
        HyBidEndCardManager().verifyImage(atURL: urlString) { available in
            isAvailable = available
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)
        return isAvailable ?? false
    }

    func test_verifyEndCardImage_supportedImage_shouldBeAvailable() {
        stub(.response(statusCode: 200, data: pngData(pixelSize: CGSize(width: 320, height: 480))))
        XCTAssertTrue(verifyEndCardImage(at: imageURL.absoluteString))
    }

    func test_verifyEndCardImage_unusableResponses_shouldNotBeAvailable() {
        XCTAssertFalse(verifyEndCardImage(at: ""))

        stub(.response(statusCode: 200, data: pngData(pixelSize: CGSize(width: 4097, height: 4097))))
        XCTAssertFalse(verifyEndCardImage(at: imageURL.absoluteString))

        stub(.response(statusCode: 404, data: pngData(pixelSize: CGSize(width: 320, height: 480))))
        XCTAssertFalse(verifyEndCardImage(at: imageURL.absoluteString))

        stub(.failure(.notConnectedToInternet))
        XCTAssertFalse(verifyEndCardImage(at: imageURL.absoluteString))
    }

    // MARK: - MRAID close card icon

    private func makeCloseCardView(iconWidth: Double, iconHeight: Double) -> HyBidMRAIDCloseCardView {
        let icon: [String: Any] = ["type": "icon", "data": ["w": iconWidth, "h": iconHeight, "url": imageURL.absoluteString]]
        return HyBidMRAIDCloseCardView(dictionary: ["ads": [["assets": [icon]]]])
    }

    private func waitForIcon(of closeCardView: HyBidMRAIDCloseCardView) {
        let iconLoaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in closeCardView.iconImageView.image != nil }, object: nil)
        wait(for: [iconLoaded], timeout: 5)
    }

    func test_closeCardIcon_shouldBeDownsampledToIconSize() {
        stub(.response(statusCode: 200, data: pngData(pixelSize: CGSize(width: 1000, height: 1000))))
        let closeCardView = makeCloseCardView(iconWidth: 50, iconHeight: 50)
        closeCardView.setIconValues()
        waitForIcon(of: closeCardView)

        XCTAssertEqual(closeCardView.iconImageView.image?.cgImage?.width, Int(50 * UIScreen.main.scale))
    }

    func test_closeCardIcon_zeroSize_shouldStillBeLoaded() {
        stub(.response(statusCode: 200, data: pngData(pixelSize: CGSize(width: 1000, height: 1000))))
        let closeCardView = makeCloseCardView(iconWidth: 0, iconHeight: 0)
        closeCardView.setIconValues()
        waitForIcon(of: closeCardView)

        XCTAssertEqual(closeCardView.iconImageView.image?.cgImage?.width, Int(UIScreen.main.scale))
    }
}
