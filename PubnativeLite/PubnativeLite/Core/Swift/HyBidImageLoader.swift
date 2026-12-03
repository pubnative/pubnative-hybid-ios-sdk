//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import Foundation
import ImageIO
import UIKit

private let HyBidImageLoaderErrorDomain = "HyBidImageLoaderError"

// Images from the ad response (content info icon, end card, custom CTA icon...) are not under our control.
// Download them with a byte limit and decode them straight to display size, so an oversized image
// can never be held or decoded at full size in the app's process (VMI-1805).
@objcMembers
public class HyBidImageLoader: NSObject {

    public static let iconMaximumByteCount = 1024 * 1024
    public static let imageMaximumByteCount = 5 * 1024 * 1024
    // Images above this pixel count are rejected before decoding.
    public static let maximumSourcePixelCount: CGFloat = 4096 * 4096
    // Tests replace it to stub the network.
    nonisolated(unsafe) static var sessionConfiguration = URLSessionConfiguration.default

    // The completion is called once, on a background queue. The download is cancelled as soon as the
    // announced or received size passes maximumByteCount.
    @discardableResult
    public static func downloadData(from url: URL, maximumByteCount: Int, completion: @escaping (Data?, URLResponse?, Error?) -> Void) -> URLSessionDataTask {
        return downloadData(with: URLRequest(url: url), maximumByteCount: maximumByteCount, completion: completion)
    }
    
    @discardableResult
    public static func downloadData(with request: URLRequest, maximumByteCount: Int, completion: @escaping (Data?, URLResponse?, Error?) -> Void) -> URLSessionDataTask {
        let delegate = HyBidLimitedDataTaskDelegate(maximumByteCount: maximumByteCount, completion: completion)
        let session = URLSession(configuration: sessionConfiguration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request)
        task.resume()
        session.finishTasksAndInvalidate()
        return task
    }

    // Downloads the image and decodes it to at most maximumPixelSize px on its longest side.
    // The completion is called once, on a background queue, with nil when the image cannot be used.
    public static func loadImage(from url: URL, maximumByteCount: Int, maximumPixelSize: CGFloat, completion: @escaping (UIImage?, Error?) -> Void) {
        downloadData(from: url, maximumByteCount: maximumByteCount) { data, _, error in
            guard let data, error == nil else {
                completion(nil, error)
                return
            }
            guard let image = downsampledImage(with: data, maximumPixelSize: maximumPixelSize) else {
                completion(nil, NSError(domain: HyBidImageLoaderErrorDomain, code: 0, userInfo: [NSLocalizedDescriptionKey: "HyBidImageLoader error: the image at \(url.absoluteString) could not be decoded."]))
                return
            }
            completion(image, nil)
        }
    }

    // Reads the pixel size from the image header and rejects the image above maximumSourcePixelCount
    // before decoding it. Otherwise decodes it to at most maximumPixelSize px on its longest side.
    public static func downsampledImage(with data: Data, maximumPixelSize: CGFloat) -> UIImage? {
        guard !data.isEmpty else { return nil }
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let pixelSize = imagePixelSize(of: source)
        guard pixelSize.width > 0, pixelSize.height > 0 else {
            HyBidLogger.warningLog(fromClass: String(describing: HyBidImageLoader.self), fromMethod: #function, withMessage: "Could not read the image size.")
            return nil
        }
        guard pixelSize.width * pixelSize.height <= maximumSourcePixelCount else {
            HyBidLogger.warningLog(fromClass: String(describing: HyBidImageLoader.self), fromMethod: #function, withMessage: String(format: "Image of %.0fx%.0f px is not supported.", pixelSize.width, pixelSize.height))
            return nil
        }
        let thumbnailOptions = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                                kCGImageSourceShouldCacheImmediately: true,
                                kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize] as CFDictionary
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        return UIImage(cgImage: thumbnail)
    }

    // Checks that the data is an image we would accept, without decoding it.
    public static func isSupportedImage(_ data: Data) -> Bool {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return false }
        let pixelSize = imagePixelSize(of: source)
        return pixelSize.width > 0 && pixelSize.height > 0 && pixelSize.width * pixelSize.height <= maximumSourcePixelCount
    }

    private static func imagePixelSize(of source: CGImageSource) -> CGSize {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return .zero }
        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        return CGSize(width: width, height: height)
    }
}

final class HyBidLimitedDataTaskDelegate: NSObject, URLSessionDataDelegate {

    private let maximumByteCount: Int
    private var completion: ((Data?, URLResponse?, Error?) -> Void)?
    private var data = Data()
    private var response: URLResponse?
    private var limitError: Error?

    init(maximumByteCount: Int, completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        self.maximumByteCount = maximumByteCount
        self.completion = completion
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        self.response = response
        if response.expectedContentLength > Int64(maximumByteCount) {
            cancel(dataTask, receivedByteCount: Int(response.expectedContentLength))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard limitError == nil else { return }
        if self.data.count + data.count > maximumByteCount {
            cancel(dataTask, receivedByteCount: self.data.count + data.count)
            return
        }
        self.data.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let completion = self.completion
        self.completion = nil
        if let limitError {
            completion?(nil, response, limitError)
        } else if let error {
            completion?(nil, response, error)
        } else {
            completion?(data, response, nil)
        }
        data = Data()
    }

    private func cancel(_ task: URLSessionDataTask, receivedByteCount: Int) {
        let message = "HyBidImageLoader error: the response from \(task.originalRequest?.url?.absoluteString ?? "") is larger than \(maximumByteCount) bytes (\(receivedByteCount) bytes)."
        limitError = NSError(domain: HyBidImageLoaderErrorDomain, code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        data = Data()
        task.cancel()
    }
}
