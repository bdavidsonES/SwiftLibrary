import Foundation

/// Builds Cloudinary image URLs (mirrors the Angular ImageService).
enum ImageService {
    static let baseBackgroundUrl = "https://res.cloudinary.com/doyu6fdne/image/upload/"
    static let baseCoverUrl = "https://res.cloudinary.com/doyu6fdne/image/upload/c_thumb,h_294,g_face/"
    static let noCoverImage = "v1628208994/Library/nocover_bjzqjd.png"

    static let standardWidth = "f_auto,q_auto,w_1440/"
    static let standardWidthSmall = "f_auto,q_auto,w_600/"

    static let backgroundLibrary = "v1661535183/Library/background-library_kj8qqw.jpg"

    static let backgroundHB = "v1661522491/Library/background-HB-2_rpaxtv.jpg"
    static let backgroundHBSmall = "v1628687852/Library/background-HB-small_yeqssw.png"

    static let backgroundND = "v1661520878/Library/background-ND-2_rzqjug.jpg"
    static let backgroundNDSmall = "v1628687892/Library/background-ND-small_xpxmvp.png"

    static let backgroundDG = "v1661523919/Library/background-DG-2_b2ojal.jpg"
    static let backgroundDGSmall = "v1628687808/Library/background-DG-small_jueplu.png"

    static let backgroundBG = "v1661523759/Library/background-BG-2_lpkatm.jpg"
    static let backgroundBGSmall = "v1628687742/Library/background-BG-small_ghe1td.png"

    static let backgroundBB = "v1661524396/Library/background-BB-2_wvfte5.jpg"
    static let backgroundBBSmall = "v1628682155/Library/background-BB-small_jafkyl.png"

    /// Cover images are always thumbnails, so they don't depend on the breakpoint.
    static func coverImagePath(_ filename: String) -> String {
        if filename.isEmpty {
            return baseCoverUrl + noCoverImage
        }
        return baseCoverUrl + filename
    }

    /// Background image for a page. `small` mirrors the XSmall breakpoint.
    static func backgroundImagePath(forCollection collectionKey: String, small: Bool) -> String {
        let path: String
        switch collectionKey {
        case "HB": path = small ? standardWidthSmall + backgroundHBSmall : standardWidth + backgroundHB
        case "ND": path = small ? standardWidthSmall + backgroundNDSmall : standardWidth + backgroundND
        case "DG": path = small ? standardWidthSmall + backgroundDGSmall : standardWidth + backgroundDG
        case "BG": path = small ? standardWidthSmall + backgroundBGSmall : standardWidth + backgroundBG
        case "BB": path = small ? standardWidthSmall + backgroundBBSmall : standardWidth + backgroundBB
        default:   path = standardWidth + backgroundLibrary
        }
        return baseBackgroundUrl + path
    }
}
