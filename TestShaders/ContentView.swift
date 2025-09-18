import SwiftUI
import MetalKit
import PhotosUI
import UIKit
import AVFoundation

// Live Camera Controller with AVCaptureSession
class LiveCameraController: NSObject, ObservableObject {
    @Published var isSessionRunning = false
    @Published var currentFrame: CVPixelBuffer?
    
    private let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var videoOutput: AVCaptureVideoDataOutput?
    
    override init() {
        super.init()
        setupCamera()
    }
    
    private func setupCamera() {
        sessionQueue.async { [weak self] in
            self?.configureCaptureSession()
        }
    }
    
    private func configureCaptureSession() {
        captureSession.beginConfiguration()
        
        // Configure session preset for high quality
        if captureSession.canSetSessionPreset(.hd1920x1080) {
            captureSession.sessionPreset = .hd1920x1080
        } else if captureSession.canSetSessionPreset(.hd1280x720) {
            captureSession.sessionPreset = .hd1280x720
        }
        
        // Add camera input
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let cameraInput = try? AVCaptureDeviceInput(device: camera),
              captureSession.canAddInput(cameraInput) else {
            captureSession.commitConfiguration()
            return
        }
        
        captureSession.addInput(cameraInput)
        
        // Add video output
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.setSampleBufferDelegate(self, queue: sessionQueue)
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
            self.videoOutput = videoOutput
        }
        
        captureSession.commitConfiguration()
    }
    
    func startSession() {
        sessionQueue.async { [weak self] in
            if !self?.captureSession.isRunning ?? true {
                self?.captureSession.startRunning()
                DispatchQueue.main.async {
                    self?.isSessionRunning = true
                }
            }
        }
    }
    
    func stopSession() {
        sessionQueue.async { [weak self] in
            if self?.captureSession.isRunning ?? false {
                self?.captureSession.stopRunning()
                DispatchQueue.main.async {
                    self?.isSessionRunning = false
                }
            }
        }
    }
    
    func capturePhoto() -> UIImage? {
        guard let currentFrame = currentFrame else { return nil }
        
        let ciImage = CIImage(cvPixelBuffer: currentFrame)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        
        return UIImage(cgImage: cgImage)
    }
}

extension LiveCameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        
        DispatchQueue.main.async { [weak self] in
            self?.currentFrame = pixelBuffer
        }
    }
}

// Camera Controller for photo picker
class CameraController: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var completion: ((UIImage?) -> Void)?
    
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
        let image = info[.originalImage] as? UIImage
        completion?(image)
        picker.dismiss(animated: true)
    }
    
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        completion?(nil)
        picker.dismiss(animated: true)
    }
}

struct VHSEffect {
    let name: String
    let shaderFunction: String
    let description: String
    let isLUT: Bool
    let lutFileName: String?
    
    init(name: String, shaderFunction: String, description: String) {
        self.name = name
        self.shaderFunction = shaderFunction
        self.description = description
        self.isLUT = false
        self.lutFileName = nil
    }
    
    init(name: String, lutFileName: String, description: String) {
        self.name = name
        self.shaderFunction = "lut_shader"
        self.description = description
        self.isLUT = true
        self.lutFileName = lutFileName
    }
}

class LUTLoader {
    static func loadLUT(named fileName: String, device: MTLDevice) -> MTLTexture? {
        // First, let's check what LUT files are actually available
        if let bundlePath = Bundle.main.resourcePath {
            let lutsPath = bundlePath + "/LUTs"
            print("Looking for LUTs in: \(lutsPath)")
            
            if let contents = try? FileManager.default.contentsOfDirectory(atPath: lutsPath) {
                print("Found files in LUTs folder: \(contents)")
            } else {
                print("LUTs folder not found or empty")
            }
        }
        
        // Try different approaches to find the file
        var url: URL?
        
        // Method 1: Try with LUTs subdirectory
        url = Bundle.main.url(forResource: fileName, withExtension: "cube", subdirectory: "LUTs")
        if url == nil {
            // Method 2: Try without subdirectory
            url = Bundle.main.url(forResource: fileName, withExtension: "cube")
        }
        if url == nil {
            // Method 3: Try to find it manually
            if let bundlePath = Bundle.main.resourcePath {
                let fullPath = bundlePath + "/LUTs/\(fileName).cube"
                if FileManager.default.fileExists(atPath: fullPath) {
                    url = URL(fileURLWithPath: fullPath)
                }
            }
        }
        
        guard let fileURL = url else {
            print("Could not find LUT file: \(fileName)")
            print("Tried looking for: \(fileName).cube")
            return nil
        }
        
        print("Found LUT file at: \(fileURL.path)")
        
        guard let cubeData = try? String(contentsOf: fileURL) else {
            print("Could not read LUT file: \(fileName)")
            return nil
        }
        
        return parseCubeFile(cubeData, device: device)
    }
    
    private static func parseCubeFile(_ content: String, device: MTLDevice) -> MTLTexture? {
        let lines = content.components(separatedBy: .newlines)
        var lutSize = 32 // Default size
        var lutData: [Float] = []
        
        for line in lines {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            
            if trimmedLine.hasPrefix("LUT_3D_SIZE") {
                let components = trimmedLine.components(separatedBy: .whitespaces)
                if components.count > 1, let size = Int(components[1]) {
                    lutSize = size
                }
            } else if !trimmedLine.isEmpty && !trimmedLine.hasPrefix("#") && !trimmedLine.hasPrefix("TITLE") && !trimmedLine.hasPrefix("LUT_3D_SIZE") {
                let components = trimmedLine.components(separatedBy: .whitespaces)
                if components.count >= 3 {
                    if let r = Float(components[0]), let g = Float(components[1]), let b = Float(components[2]) {
                        lutData.append(r)
                        lutData.append(g)
                        lutData.append(b)
                        lutData.append(1.0) // Alpha
                    }
                }
            }
        }
        
        guard lutData.count == lutSize * lutSize * lutSize * 4 else {
            print("Invalid LUT data size")
            return nil
        }
        
        let textureDescriptor = MTLTextureDescriptor()
        textureDescriptor.textureType = .type3D
        textureDescriptor.pixelFormat = .rgba32Float
        textureDescriptor.width = lutSize
        textureDescriptor.height = lutSize
        textureDescriptor.depth = lutSize
        textureDescriptor.usage = [.shaderRead]
        
        guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
            return nil
        }
        
        let bytesPerRow = lutSize * 4 * MemoryLayout<Float>.size
        let bytesPerImage = bytesPerRow * lutSize
        
        texture.replace(region: MTLRegionMake3D(0, 0, 0, lutSize, lutSize, lutSize),
                       mipmapLevel: 0,
                       slice: 0,
                       withBytes: lutData,
                       bytesPerRow: bytesPerRow,
                       bytesPerImage: bytesPerImage)
        
        return texture
    }
}

struct MetalVHSView: UIViewRepresentable {
    let effect: VHSEffect
    let selectedImage: UIImage?
    let liveCamera: LiveCameraController?
    let isLiveMode: Bool
    
    init(effect: VHSEffect, selectedImage: UIImage? = nil, liveCamera: LiveCameraController? = nil, isLiveMode: Bool = false) {
        self.effect = effect
        self.selectedImage = selectedImage
        self.liveCamera = liveCamera
        self.isLiveMode = isLiveMode
    }
    
    func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.delegate = context.coordinator
        mtkView.framebufferOnly = false
        mtkView.preferredFramesPerSecond = 60
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        
        // Better rendering settings for quality
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        
        return mtkView
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.updateShader(effect: effect)
        context.coordinator.setLiveMode(isLiveMode, camera: liveCamera)
        
        if !isLiveMode, let image = selectedImage {
            context.coordinator.updateTexture(with: image)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, MTKViewDelegate {
        var parent: MetalVHSView
        var pipelineState: MTLRenderPipelineState?
        var commandQueue: MTLCommandQueue?
        var texture: MTLTexture?
        var lutTexture: MTLTexture?
        var vertexBuffer: MTLBuffer?
        var device: MTLDevice?
        var library: MTLLibrary?
        var currentEffect: VHSEffect?
        var textureCache: CVMetalTextureCache?
        var isLiveMode = false
        var liveCamera: LiveCameraController?

        init(_ parent: MetalVHSView) {
            self.parent = parent
            super.init()
            setupMetal()
        }

        func setupMetal() {
            guard let device = MTLCreateSystemDefaultDevice(),
                  let library = device.makeDefaultLibrary() else { return }
            
            self.device = device
            self.library = library
            commandQueue = device.makeCommandQueue()
            
            // Create texture cache for live camera
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)

            // Create vertices with proper aspect ratio handling
            let vertices: [SIMD2<Float>] = [
                [-1, -1], [1, -1], [-1, 1],
                [1, -1], [1, 1], [-1, 1]
            ]
            vertexBuffer = device.makeBuffer(bytes: vertices, length: MemoryLayout<SIMD2<Float>>.stride * vertices.count, options: [])

            // Create a default texture
            createDefaultTexture()
            
            // Initial shader setup
            updateShader(effect: parent.effect)
        }
        
        func setLiveMode(_ live: Bool, camera: LiveCameraController?) {
            isLiveMode = live
            liveCamera = camera
        }
        
        func createDefaultTexture() {
            guard let device = device else { return }
            
            // Try to load "Usuario" image from Assets first
            if let image = UIImage(named: "Usuario"),
               let cgImage = image.cgImage {
                updateTexture(with: image)
                return
            }
            
            // Fallback to gradient pattern with higher resolution
            let width = 512
            let height = 512
            let bytesPerPixel = 4
            let bytesPerRow = width * bytesPerPixel
            let totalBytes = height * bytesPerRow
            
            var pixels = [UInt8](repeating: 0, count: totalBytes)
            
            // Create a more interesting gradient pattern
            for y in 0..<height {
                for x in 0..<width {
                    let index = (y * width + x) * 4
                    let normalizedX = Float(x) / Float(width)
                    let normalizedY = Float(y) / Float(height)
                    
                    pixels[index] = UInt8(255 * normalizedX)     // R
                    pixels[index + 1] = UInt8(255 * normalizedY) // G
                    pixels[index + 2] = UInt8(255 * (normalizedX + normalizedY) / 2) // B
                    pixels[index + 3] = 255                      // A
                }
            }
            
            let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            textureDescriptor.usage = [.shaderRead, .renderTarget]
            
            texture = device.makeTexture(descriptor: textureDescriptor)
            texture?.replace(region: MTLRegionMake2D(0, 0, width, height),
                           mipmapLevel: 0,
                           withBytes: pixels,
                           bytesPerRow: bytesPerRow)
        }
        
        func updateTexture(with image: UIImage) {
            guard let device = device else { return }
            
            // Ensure proper image orientation and quality
            let fixedImage = fixImageOrientation(image)
            guard let cgImage = fixedImage.cgImage else { return }
            
            let textureLoader = MTKTextureLoader(device: device)
            let options: [MTKTextureLoader.Option: Any] = [
                .SRGB: false,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue,
                .textureStorageMode: MTLStorageMode.shared.rawValue
            ]
            
            texture = try? textureLoader.newTexture(cgImage: cgImage, options: options)
        }
        
        func fixImageOrientation(_ image: UIImage) -> UIImage {
            guard image.imageOrientation != .up else { return image }
            
            UIGraphicsBeginImageContextWithOptions(image.size, false, image.scale)
            defer { UIGraphicsEndImageContext() }
            
            image.draw(in: CGRect(origin: .zero, size: image.size))
            return UIGraphicsGetImageFromCurrentImageContext() ?? image
        }
        
        func createTextureFromPixelBuffer(_ pixelBuffer: CVPixelBuffer) -> MTLTexture? {
            guard let textureCache = textureCache else { return nil }
            
            let width = CVPixelBufferGetWidth(pixelBuffer)
            let height = CVPixelBufferGetHeight(pixelBuffer)
            
            var cvMetalTexture: CVMetalTexture?
            let status = CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault,
                textureCache,
                pixelBuffer,
                nil,
                .bgra8Unorm,
                width,
                height,
                0,
                &cvMetalTexture
            )
            
            guard status == kCVReturnSuccess,
                  let metalTexture = cvMetalTexture else { return nil }
            
            return CVMetalTextureGetTexture(metalTexture)
        }
        
        func updateShader(effect: VHSEffect) {
            guard let device = device,
                  let library = library,
                  let vertexFunc = library.makeFunction(name: "vertex_main"),
                  let fragmentFunc = library.makeFunction(name: effect.shaderFunction) else { return }

            currentEffect = effect
            
            // Load LUT texture if this is a LUT effect
            if effect.isLUT, let lutFileName = effect.lutFileName {
                lutTexture = LUTLoader.loadLUT(named: lutFileName, device: device)
            } else {
                lutTexture = nil
            }

            let pipelineDescriptor = MTLRenderPipelineDescriptor()
            pipelineDescriptor.vertexFunction = vertexFunc
            pipelineDescriptor.fragmentFunction = fragmentFunc
            pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm

            pipelineState = try? device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        }

        func draw(in view: MTKView) {
            guard let pipelineState = pipelineState,
                  let commandQueue = commandQueue,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let renderPassDescriptor = view.currentRenderPassDescriptor,
                  let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor),
                  let vertexBuffer = vertexBuffer else { return }

            // Update texture from live camera if in live mode
            var currentTexture = texture
            if isLiveMode, let camera = liveCamera, let pixelBuffer = camera.currentFrame {
                currentTexture = createTextureFromPixelBuffer(pixelBuffer) ?? texture
            }
            
            guard let finalTexture = currentTexture else { return }

            renderEncoder.setRenderPipelineState(pipelineState)
            renderEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            renderEncoder.setFragmentTexture(finalTexture, index: 0)
            
            // Set LUT texture if available
            if let lutTexture = lutTexture {
                renderEncoder.setFragmentTexture(lutTexture, index: 1)
            }
            
            // Create high-quality sampler
            let samplerDescriptor = MTLSamplerDescriptor()
            samplerDescriptor.minFilter = .linear
            samplerDescriptor.magFilter = .linear
            samplerDescriptor.mipFilter = .linear
            samplerDescriptor.sAddressMode = .clampToEdge
            samplerDescriptor.tAddressMode = .clampToEdge
            
            let sampler = view.device?.makeSamplerState(descriptor: samplerDescriptor)
            renderEncoder.setFragmentSamplerState(sampler, index: 0)
            renderEncoder.setFragmentSamplerState(sampler, index: 1)
            
            renderEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            renderEncoder.endEncoding()
            
            if let drawable = view.currentDrawable {
                commandBuffer.present(drawable)
            }
            commandBuffer.commit()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            // Handle size changes
        }
    }
}

struct ContentView: View {
    @State private var selectedEffect = 0
    @State private var selectedImage: UIImage?
    @State private var showingImagePicker = false
    @State private var showingCamera = false
    @State private var isLiveCameraMode = false
    @State private var photoItem: PhotosPickerItem?
    @State private var cameraController = CameraController()
    @State private var liveCameraController = LiveCameraController()
    
    let vhsEffects = [
        // No Filter Option
        VHSEffect(name: "No Filter", shaderFunction: "no_filter", description: "Original image without effects"),
        
        // VHS Effects
        VHSEffect(name: "Classic VHS", shaderFunction: "vhs_classic", description: "Traditional VHS tape look"),
        VHSEffect(name: "Glitch", shaderFunction: "vhs_glitch", description: "Digital glitch artifacts"),
        VHSEffect(name: "Vintage Sepia", shaderFunction: "vhs_sepia", description: "Warm sepia tones"),
        VHSEffect(name: "Neon", shaderFunction: "vhs_neon", description: "Retro neon aesthetic"),
        VHSEffect(name: "Damaged Tape", shaderFunction: "vhs_damaged", description: "Heavily corrupted tape"),
        VHSEffect(name: "Security Cam", shaderFunction: "vhs_security", description: "Old CCTV security camera"),
        
        // LUT Effects
        VHSEffect(name: "Film Classic", lutFileName: "Film Classic", description: "Classic film look"),
        VHSEffect(name: "Cine Film", lutFileName: "Cine Film", description: "Cinematic film aesthetic"),
        VHSEffect(name: "Portra 400", lutFileName: "Portra 400", description: "Kodak Portra 400 film"),
        VHSEffect(name: "Portra 800", lutFileName: "Portra 800", description: "Kodak Portra 800 film"),
        VHSEffect(name: "Nostalgia", lutFileName: "Nostalgia", description: "Nostalgic vintage look"),
        VHSEffect(name: "Warm Cinema", lutFileName: "Warm Cinema", description: "Warm cinematic tones"),
        VHSEffect(name: "Night City", lutFileName: "Night City", description: "Urban night aesthetic"),
        VHSEffect(name: "Tokyo Night", lutFileName: "Tokyo Night", description: "Neon Tokyo vibes"),
        VHSEffect(name: "Forest Greens", lutFileName: "Forest Greens", description: "Natural green tones"),
        VHSEffect(name: "Gold Rush", lutFileName: "Gold Rush LOG", description: "Golden hour look"),
        VHSEffect(name: "Guardian", lutFileName: "Guardian", description: "Epic guardian look"),
        VHSEffect(name: "Interstellar", lutFileName: "Interstellar", description: "Sci-fi space aesthetic"),
        VHSEffect(name: "American Sugar", lutFileName: "American Sugar", description: "Sweet American look"),
        VHSEffect(name: "Warm Sugar", lutFileName: "Warm Sugar", description: "Warm and sweet tones"),
        
        // Digital Effects
        VHSEffect(name: "Film Grain", shaderFunction: "film_grain_effect", description: "Add analog film grain"),
        VHSEffect(name: "Chromatic Aberration", shaderFunction: "chromatic_aberration", description: "RGB channel separation"),
        VHSEffect(name: "Vignette", shaderFunction: "vignette_effect", description: "Dark edges effect"),
        VHSEffect(name: "Motion Blur", shaderFunction: "motion_blur_effect", description: "Smooth motion blur"),
        VHSEffect(name: "Color Enhance", shaderFunction: "color_adjustments", description: "Enhanced colors"),
        VHSEffect(name: "Bloom", shaderFunction: "bloom_effect", description: "Bright glow effect")
    ]
    
    var body: some View {
        VStack {
            // Metal View
            MetalVHSView(
                effect: vhsEffects[selectedEffect], 
                selectedImage: selectedImage,
                liveCamera: isLiveCameraMode ? liveCameraController : nil
            )
                .ignoresSafeArea()
            
            // Bottom controls
            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(vhsEffects[selectedEffect].name)
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                        
                        Text(vhsEffects[selectedEffect].description)
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                    
                    Spacer()
                    
                    // Live camera toggle
                    Button(action: {
                        isLiveCameraMode.toggle()
                        if isLiveCameraMode {
                            liveCameraController.startSession()
                        } else {
                            liveCameraController.stopSession()
                        }
                    }) {
                        Image(systemName: isLiveCameraMode ? "video.fill" : "video")
                            .font(.title2)
                            .foregroundColor(.white)
                            .padding(8)
                            .background(isLiveCameraMode ? Color.red.opacity(0.8) : Color.orange.opacity(0.6))
                            .clipShape(Circle())
                    }
                    
                    // Camera capture button
                    Button(action: {
                        if isLiveCameraMode {
                            liveCameraController.capturePhoto { image in
                                selectedImage = image
                                isLiveCameraMode = false
                                liveCameraController.stopSession()
                            }
                        } else {
                            showingCamera = true
                        }
                    }) {
                        Image(systemName: "camera")
                            .font(.title2)
                            .foregroundColor(.white)
                            .padding(8)
                            .background(Color.green.opacity(0.6))
                            .clipShape(Circle())
                    }
                    
                    // Image picker button
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Image(systemName: "photo.badge.plus")
                            .font(.title2)
                            .foregroundColor(.white)
                            .padding(8)
                            .background(Color.blue.opacity(0.6))
                            .clipShape(Circle())
                    }
                    
                    // Type indicator
                    Text(getEffectType())
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(getEffectColor())
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                
                // Effect selector
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(0..<vhsEffects.count, id: \.self) { index in
                            Button(action: {
                                selectedEffect = index
                            }) {
                                VStack {
                                    Circle()
                                        .fill(selectedEffect == index ? 
                                              getEffectColor(for: index) : 
                                              Color.gray)
                                        .frame(width: 50, height: 50)
                                        .overlay(
                                            Text("\(index + 1)")
                                                .foregroundColor(.white)
                                                .fontWeight(.bold)
                                        )
                                    
                                    Text(vhsEffects[index].name)
                                        .font(.caption)
                                        .foregroundColor(selectedEffect == index ? 
                                                       getEffectColor(for: index) : 
                                                       .gray)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding()
            .background(Color.black.opacity(0.8))
        }
        .background(Color.black)
        .onAppear {
            liveCameraController.setupSession()
        }
        .onDisappear {
            liveCameraController.stopSession()
        }
        .sheet(isPresented: $showingCamera) {
            CameraView(controller: cameraController) { image in
                selectedImage = image
                showingCamera = false
            }
        }
        .onChange(of: photoItem) { _, newItem in
            Task {
                if let newItem = newItem,
                   let data = try? await newItem.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    selectedImage = image
                }
            }
        }
    }
    
    // Helper functions for effect colors
    private func getEffectType() -> String {
        let effect = vhsEffects[selectedEffect]
        if effect.name == "No Filter" {
            return "NONE"
        } else if effect.isLUT {
            return "LUT"
        } else {
            return "VHS"
        }
    }
    
    private func getEffectColor() -> Color {
        let effect = vhsEffects[selectedEffect]
        if effect.name == "No Filter" {
            return Color.gray
        } else if effect.isLUT {
            return Color.blue
        } else {
            return Color.red
        }
    }
    
    private func getEffectColor(for index: Int) -> Color {
        let effect = vhsEffects[index]
        if effect.name == "No Filter" {
            return Color.gray
        } else if effect.isLUT {
            return Color.blue
        } else {
            return Color.red
        }
    }
}

// Camera View
struct CameraView: UIViewControllerRepresentable {
    let controller: CameraController
    let completion: (UIImage?) -> Void
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = controller
        picker.sourceType = .camera
        picker.allowsEditing = false
        controller.completion = completion
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
}

#Preview {
    ContentView()
}
