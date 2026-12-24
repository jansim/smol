// swift-tools-version: 6.0
import PackageDescription

// Each kind of file has a module (SmolVideo, SmolAudio, SmolImage, SmolPDF) that knows its settings and
// compresses it. They share SmolCore, and SmolModules lists them for the app and the command-line tool.
//
// Videos and audio are compressed with ffmpeg, which is not bundled: it is found at run time, e.g. where
// Homebrew puts it (`brew install ffmpeg`). See Sources/SmolFFmpeg/FFmpeg.swift.

// C/C++ libraries are git submodules in Vendor/<target>/<library>, pinned to releases
// (clone with --recursive). Each Vendor/<target> folder adds the config headers their own build
// systems would generate. Their code is built with warnings off: it isn't ours to fix.
let quiet: [CSetting] = [.unsafeFlags(["-w"])]
let quietCXX: [CXXSetting] = [.unsafeFlags(["-w"])]

// mozjpeg 4.1.5: the library sources (JPEG_SOURCES in its CMakeLists.txt), arithmetic decoding,
// no SIMD. Files such as jccolext.c are #included by others and stay out of this list.
let mozjpeg = """
    jcapimin jcapistd jccoefct jccolor jcdctmgr jchuff jcext jcicc jcinit jcmainct jcmarker jcmaster
    jcomapi jcparam jcphuff jcprepct jcsample jctrans jdapimin jdapistd jdatadst jdatasrc jdcoefct
    jdcolor jddctmgr jdhuff jdicc jdinput jdmainct jdmarker jdmaster jdmerge jdphuff jdpostct jdsample
    jdtrans jerror jfdctflt jfdctfst jfdctint jidctflt jidctfst jidctint jidctred jquant1 jquant2 jutils
    jmemmgr jmemnobs jaricom jdarith jsimd_none
    """.split(whereSeparator: \.isWhitespace).map { "mozjpeg/\($0).c" }

// Header folders inside the submodules, for the targets that use them.
let qpdfHeaders = "../../Vendor/CQPDF/qpdf/include"
let jpegHeaders = "../../Vendor/CJPEG/mozjpeg"
let deflateHeaders = "../../Vendor/CDeflate/libdeflate"
let pngHeaders = "../../Vendor/CPNG/lodepng"
let resizeHeaders = "../../Vendor/CResize/stb_image_resize" // only a header, compiled by raster.cc

let package = Package(
    name: "smol",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SmolApp", targets: ["SmolApp"]),
        .executable(name: "smol", targets: ["smol"]),
        .library(name: "SmolModules", targets: ["SmolModules"]),
    ],
    targets: [
        // MARK: Libraries

        // mozjpeg: JPEG decoding and (smaller) encoding.
        .target(
            name: "CJPEG",
            path: "Vendor/CJPEG",
            sources: mozjpeg,
            cSettings: quiet + [.headerSearchPath("config"), .headerSearchPath("mozjpeg")]
        ),
        // libdeflate: Flate compression that beats zlib.
        .target(
            name: "CDeflate",
            path: "Vendor/CDeflate",
            sources: [
                "adler32.c", "deflate_compress.c", "deflate_decompress.c", "utils.c", "zlib_compress.c",
                "zlib_decompress.c", "x86/cpu_features.c", "arm/cpu_features.c",
            ].map { "libdeflate/lib/\($0)" },
            cSettings: quiet + [.headerSearchPath("libdeflate")]
        ),
        // lodepng: reads and writes PNGs in the smallest form that holds them; libdeflate compresses them.
        .target(name: "CPNG", path: "Vendor/CPNG", sources: ["lodepng/lodepng.cpp"], cxxSettings: quietCXX),
        // qpdf: the PDF object model, stream filters, encryption and writer.
        .target(
            name: "CQPDF",
            dependencies: ["CJPEG"],
            path: "Vendor/CQPDF",
            exclude: [
                // Other crypto providers, the command-line job layer, a file #included by others,
                // and CMake inputs (config/qpdf/qpdf-config.h replaces the template).
                "QPDFCrypto_gnutls.cc", "QPDFCrypto_openssl.cc", "QPDFJob.cc", "QPDFJob_argv.cc",
                "QPDFJob_config.cc", "QPDFJob_json.cc", "qpdfjob-c.cc", "QPDFArgParser.cc", "sph/md_helper.c",
                "CMakeLists.txt", "qpdf/qpdf-config.h.in",
            ].map { "qpdf/libqpdf/\($0)" },
            sources: ["qpdf/libqpdf"],
            cSettings: quiet + [.headerSearchPath("config"), .headerSearchPath("qpdf/include"), .headerSearchPath("qpdf/libqpdf")],
            cxxSettings: quietCXX + [
                .headerSearchPath("config"), .headerSearchPath("qpdf/include"), .headerSearchPath("qpdf/libqpdf"),
                .headerSearchPath("../CJPEG/mozjpeg"), .define("QPDF_DISABLE_QTC", to: "1"),
            ],
            linkerSettings: [.linkedLibrary("z")]
        ),

        // MARK: Engines (C++ with a C interface)

        // JPEG, Flate and scaling, for both engines.
        .target(
            name: "SmolCodecs",
            dependencies: ["CJPEG", "CDeflate"],
            cSettings: [.headerSearchPath(jpegHeaders)],
            cxxSettings: [.headerSearchPath(deflateHeaders), .headerSearchPath(resizeHeaders)]
        ),
        .target(
            name: "SmolPDFEngine",
            dependencies: ["CQPDF", "SmolCodecs"],
            cxxSettings: [.headerSearchPath(qpdfHeaders)]
        ),
        .target(name: "SmolImageEngine", dependencies: ["CPNG", "SmolCodecs"], cxxSettings: [.headerSearchPath(pngHeaders)]),

        // MARK: Modules

        .target(name: "SmolCore"),
        .target(name: "SmolFFmpeg", dependencies: ["SmolCore"]),
        .target(name: "SmolVideo", dependencies: ["SmolCore", "SmolFFmpeg"]),
        .target(name: "SmolAudio", dependencies: ["SmolCore", "SmolFFmpeg"]),
        .target(name: "SmolImage", dependencies: ["SmolCore", "SmolImageEngine"]),
        .target(name: "SmolPDF", dependencies: ["SmolCore", "SmolPDFEngine"]),
        .target(name: "SmolModules", dependencies: ["SmolCore", "SmolFFmpeg", "SmolVideo", "SmolAudio", "SmolImage", "SmolPDF"]),

        // MARK: App and command-line tool

        .executableTarget(name: "SmolApp", dependencies: ["SmolModules"]),
        .executableTarget(name: "smol", dependencies: ["SmolModules"]),

        .testTarget(name: "SmolTests", dependencies: ["SmolModules"]),
    ],
    swiftLanguageModes: [.v5],
    cxxLanguageStandard: .cxx20
)
