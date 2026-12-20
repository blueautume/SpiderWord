#import "KokoroInference.h"

#define ORT_API_MANUAL_INIT
#if TARGET_OS_OSX
#include <onnxruntimeMac/onnxruntime_cxx_api.h>
#elif __has_include(<onnxruntime/onnxruntime_cxx_api.h>)
#include <onnxruntime/onnxruntime_cxx_api.h>
#else
#include <onnxruntime_cxx_api.h>
#endif

#include <algorithm>
#include <array>
#include <cstdlib>
#include <exception>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <vector>

namespace {
void setError(NSError **error, NSString *description) {
    if (error) {
        *error = [NSError errorWithDomain:@"WordWeb.Kokoro" code:1
                                  userInfo:@{NSLocalizedDescriptionKey: description}];
    }
}

struct Graph {
    Ort::Env environment{ORT_LOGGING_LEVEL_ERROR, "WordWeb"};
    Ort::Session session{nullptr};
    Ort::MemoryInfo memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);

    explicit Graph(const char *path) {
        environment.DisableTelemetryEvents();
        Ort::SessionOptions options;
        NSInteger processors = NSProcessInfo.processInfo.activeProcessorCount;
        options.SetIntraOpNumThreads(static_cast<int>(std::min<NSInteger>(4, std::max<NSInteger>(1, processors))));
        session = Ort::Session(environment, path, options);
    }
};
}

@implementation KokoroSynthesisRequest {
    BOOL _cancelled;
    std::unique_ptr<Ort::RunOptions> _options;
}

- (BOOL)isCancelled {
    @synchronized(self) {
        return _cancelled;
    }
}

- (void)cancel {
    @synchronized(self) {
        if (_cancelled) return;
        _cancelled = YES;
        if (_options) {
            // SetTerminate is thread-safe. Its C API status can be released here
            // without allowing a C++ exception to cross the Swift boundary.
            OrtStatus *status = Ort::GetApi().RunOptionsSetTerminate(*_options);
            if (status) Ort::GetApi().ReleaseStatus(status);
        }
    }
}

- (Ort::RunOptions *)runOptions {
    @synchronized(self) {
        if (_cancelled) return nullptr;
        if (!_options) _options = std::make_unique<Ort::RunOptions>();
        return _options.get();
    }
}
@end

@implementation KokoroInference {
    std::unique_ptr<Graph> _graph;
}

- (nullable instancetype)initWithModelURL:(NSURL *)modelURL error:(NSError **)error {
    self = [super init];
    if (!self) return nil;
    try {
        // Disable the 1DS uploader before the first ORT API or environment is created.
        static std::once_flag initialize;
        std::call_once(initialize, [] {
            if (setenv("ORT_DISABLE_TELEMETRY", "1", 1) != 0) {
                throw std::runtime_error("Could not configure offline inference.");
            }
            Ort::InitApi();
        });
        _graph = std::make_unique<Graph>(modelURL.fileSystemRepresentation);
        return self;
    } catch (const std::exception &exception) {
        setError(error, [NSString stringWithUTF8String:exception.what()]);
        return nil;
    }
}

- (nullable NSData *)inferTokens:(NSData *)tokens
                           style:(NSData *)style
                         request:(KokoroSynthesisRequest *)request
                           error:(NSError **)error {
    if (tokens.length == 0 || tokens.length > 510 || style.length != 256 * sizeof(float)) {
        setError(error, @"Invalid Kokoro token or style dimensions.");
        return nil;
    }
    try {
        Ort::RunOptions *runOptions = [request runOptions];
        if (!runOptions) {
            setError(error, @"Kokoro synthesis cancelled.");
            return nil;
        }

        const auto *ids = static_cast<const uint8_t *>(tokens.bytes);
        std::vector<int64_t> padded(tokens.length + 2);
        std::copy(ids, ids + tokens.length, padded.begin() + 1);
        std::array<float, 256> voice;
        [style getBytes:voice.data() length:sizeof(voice)];
        float speed = 1.0f;
        const int64_t tokenShape[] = {1, static_cast<int64_t>(padded.size())};
        const int64_t styleShape[] = {1, 256};
        const int64_t speedShape[] = {1};
        const char *inputNames[] = {"tokens", "style", "speed"};
        const char *outputNames[] = {"audio"};
        Ort::Value inputs[] = {
            Ort::Value::CreateTensor<int64_t>(_graph->memory, padded.data(), padded.size(), tokenShape, 2),
            Ort::Value::CreateTensor<float>(_graph->memory, voice.data(), voice.size(), styleShape, 2),
            Ort::Value::CreateTensor<float>(_graph->memory, &speed, 1, speedShape, 1)
        };
        auto outputs = _graph->session.Run(*runOptions, inputNames, inputs, 3, outputNames, 1);
        auto info = outputs.front().GetTensorTypeAndShapeInfo();
        if (info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT ||
            info.GetDimensionsCount() != 1 || info.GetElementCount() == 0) {
            setError(error, @"Kokoro returned invalid mono audio.");
            return nil;
        }
        return [NSData dataWithBytes:outputs.front().GetTensorData<float>()
                              length:info.GetElementCount() * sizeof(float)];
    } catch (const std::exception &exception) {
        setError(error, [NSString stringWithUTF8String:exception.what()]);
        return nil;
    }
}
@end
