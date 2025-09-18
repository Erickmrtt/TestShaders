//
//  Shaders.metal
//  TestShaders
//
//  Created by Erick Moraes Teixeira on 15/09/25.
//

#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(const device float2* vertex_array [[buffer(0)]],
                             unsigned int vid [[vertex_id]]) {
    VertexOut out;
    out.position = float4(vertex_array[vid], 0.0, 1.0);
    // Fix UV coordinates to prevent image rotation and distortion
    out.uv = float2((vertex_array[vid].x + 1.0) * 0.5, (vertex_array[vid].y + 1.0) * 0.5);
    return out;
}

// Classic VHS Effect
fragment float4 vhs_classic(VertexOut in [[stage_in]],
                            texture2d<float> inputTexture [[texture(0)]],
                            sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Scanlines
    float scanline = 0.9 + 0.1 * sin(uv.y * 480.0 * 3.1415);
    
    // Horizontal distortion
    uv.x += 0.01 * sin(uv.y * 40.0 + 10.0 * sin(uv.y * 2.0));
    
    // Noise
    float noise = fract(sin(dot(uv, float2(12.9898,78.233))) * 43758.5453);
    
    // Original texture
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Chroma shift
    color.r = color.r * (1.0 - 0.05 * noise);
    color.g = color.g * (1.0 - 0.03 * noise);
    color.b = color.b * (1.0 - 0.07 * noise);
    
    // Apply scanline and noise
    color.rgb *= scanline;
    color.rgb += 0.04 * noise;
    
    // Variable brightness
    color.rgb *= 0.95 + 0.05 * sin(uv.y * 20.0 + uv.x * 10.0);
    
    return color;
}

// Glitch VHS Effect
fragment float4 vhs_glitch(VertexOut in [[stage_in]],
                           texture2d<float> inputTexture [[texture(0)]],
                           sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Strong horizontal glitches
    float glitch = step(0.95, fract(sin(uv.y * 100.0) * 43758.5453));
    uv.x += glitch * 0.1 * sin(uv.y * 50.0);
    
    // RGB shift for glitch effect
    float4 color;
    color.r = inputTexture.sample(inputSampler, uv + float2(0.005, 0)).r;
    color.g = inputTexture.sample(inputSampler, uv).g;
    color.b = inputTexture.sample(inputSampler, uv - float2(0.005, 0)).b;
    color.a = 1.0;
    
    // Digital noise
    float noise = fract(sin(dot(uv, float2(12.9898,78.233))) * 43758.5453);
    color.rgb += noise * 0.1;
    
    // Scanlines
    float scanline = sin(uv.y * 800.0) * 0.1 + 0.9;
    color.rgb *= scanline;
    
    return color;
}

// Vintage Sepia VHS
fragment float4 vhs_sepia(VertexOut in [[stage_in]],
                          texture2d<float> inputTexture [[texture(0)]],
                          sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Slight distortion
    uv.x += 0.005 * sin(uv.y * 20.0);
    
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Convert to sepia
    float gray = dot(color.rgb, float3(0.299, 0.587, 0.114));
    color.rgb = float3(gray) * float3(1.2, 1.0, 0.8);
    
    // Add vintage warmth
    color.rgb *= float3(1.1, 0.95, 0.7);
    
    // Vignette effect
    float2 center = uv - 0.5;
    float vignette = 1.0 - dot(center, center) * 1.5;
    color.rgb *= vignette;
    
    // Light scanlines
    float scanline = 0.95 + 0.05 * sin(uv.y * 400.0 * 3.1415);
    color.rgb *= scanline;
    
    return color;
}

// Neon VHS Effect
fragment float4 vhs_neon(VertexOut in [[stage_in]],
                         texture2d<float> inputTexture [[texture(0)]],
                         sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Wave distortion
    uv.x += 0.02 * sin(uv.y * 10.0 + uv.x * 20.0);
    uv.y += 0.01 * cos(uv.x * 15.0);
    
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Enhance colors for neon effect
    color.rgb = pow(color.rgb, float3(0.8));
    color.rgb *= 1.3;
    
    // Add cyan/magenta tint
    color.r *= 1.2;
    color.b *= 1.4;
    
    // Strong scanlines
    float scanline = 0.8 + 0.2 * sin(uv.y * 600.0 * 3.1415);
    color.rgb *= scanline;
    
    // Glow effect
    color.rgb += 0.1;
    
    return color;
}

// Damaged Tape Effect
fragment float4 vhs_damaged(VertexOut in [[stage_in]],
                            texture2d<float> inputTexture [[texture(0)]],
                            sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Random horizontal tears
    float tear = step(0.98, fract(sin(uv.y * 80.0) * 43758.5453));
    uv.x += tear * 0.2;
    
    // Vertical tracking issues
    float tracking = sin(uv.y * 5.0) * 0.01;
    uv.x += tracking;
    
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Heavy noise
    float noise = fract(sin(dot(uv, float2(12.9898,78.233))) * 43758.5453);
    color.rgb += noise * 0.15;
    
    // Color bleeding
    color.r *= 0.9;
    color.g *= 1.1;
    
    // Flickering
    float flicker = 0.9 + 0.1 * sin(uv.y * 1000.0);
    color.rgb *= flicker;
    
    return color;
}

// Security Camera / CCTV Effect
fragment float4 vhs_security(VertexOut in [[stage_in]],
                             texture2d<float> inputTexture [[texture(0)]],
                             sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // UV distortion - subtle horizontal warping
    uv.x += 0.002 * sin(uv.y * 20.0);
    
    // Sample original texture
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Convert to grayscale (pure black and white)
    float gray = dot(color.rgb, float3(0.299, 0.587, 0.114));
    color.rgb = float3(gray);
    
    // Subtle grain noise over whole image
    float grainNoise = fract(sin(dot(uv, float2(12.9898, 78.233))) * 43758.5453);
    color.rgb += (grainNoise - 0.5) * 0.08;
    
    // Random vertical noise lines moving up and down
    float verticalNoise = step(0.98, fract(sin(uv.x * 100.0) * 43758.5453));
    color.rgb += verticalNoise * 0.3;
    
    // Horizontal scanlines
    float scanline = sin(uv.y * 500.0) * 0.04 + 0.96;
    color.rgb *= scanline;
    
    // Additional noise on top and bottom edges
    float edgeNoise = 0.0;
    if (uv.y < 0.1 || uv.y > 0.9) {
        edgeNoise = fract(sin(dot(uv, float2(93.9898, 67.345))) * 23421.631) * 0.2;
    }
    color.rgb += edgeNoise;
    
    // Random horizontal lines moving along Y axis
    float movingLines = step(0.995, fract(sin((uv.y + uv.x * 0.1) * 80.0) * 43758.5453));
    color.rgb += movingLines * 0.4;
    
    // Contrast and brightness adjustment for security camera look
    color.rgb = (color.rgb - 0.5) * 1.2 + 0.45;
    
    // Slight vignette
    float2 center = uv - 0.5;
    float vignette = 1.0 - dot(center, center) * 0.8;
    color.rgb *= max(vignette, 0.6);
    
    return color;
}

// LUT Application Shader
fragment float4 lut_shader(VertexOut in [[stage_in]],
                           texture2d<float> inputTexture [[texture(0)]],
                           texture3d<float> lutTexture [[texture(1)]],
                           sampler inputSampler [[sampler(0)]],
                           sampler lutSampler [[sampler(1)]]) {
    float2 uv = in.uv;
    
    // Sample original texture
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Clamp color values to [0,1] range
    color.rgb = clamp(color.rgb, 0.0, 1.0);
    
    // Apply LUT lookup
    float3 lutColor = lutTexture.sample(lutSampler, color.rgb).rgb;
    
    return float4(lutColor, color.a);
}

// No Filter - Original Image
fragment float4 no_filter(VertexOut in [[stage_in]],
                          texture2d<float> inputTexture [[texture(0)]],
                          sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Simply return the original texture without any modifications
    float4 color = inputTexture.sample(inputSampler, uv);
    
    return color;
}

// Film Grain Effect
fragment float4 film_grain_effect(VertexOut in [[stage_in]],
                                  texture2d<float> inputTexture [[texture(0)]],
                                  sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Generate noise
    float2 noiseUV = uv * 800.0;
    float noise1 = fract(sin(dot(noiseUV, float2(12.9898, 78.233))) * 43758.5453);
    float noise2 = fract(sin(dot(noiseUV + float2(1.0, 1.0), float2(12.9898, 78.233))) * 43758.5453);
    float noise = (noise1 + noise2) * 0.5;
    
    // Apply grain
    float grainIntensity = 0.15;
    color.rgb += (noise - 0.5) * grainIntensity;
    
    return color;
}

// Chromatic Aberration
fragment float4 chromatic_aberration(VertexOut in [[stage_in]],
                                     texture2d<float> inputTexture [[texture(0)]],
                                     sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Aberration amount
    float amount = 0.008;
    float2 offset = (uv - 0.5) * amount;
    
    // Sample RGB channels with different offsets
    float r = inputTexture.sample(inputSampler, uv + offset).r;
    float g = inputTexture.sample(inputSampler, uv).g;
    float b = inputTexture.sample(inputSampler, uv - offset).b;
    
    return float4(r, g, b, 1.0);
}

// Vignette Effect
fragment float4 vignette_effect(VertexOut in [[stage_in]],
                               texture2d<float> inputTexture [[texture(0)]],
                               sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Vignette calculation
    float2 center = uv - 0.5;
    float vignette = 1.0 - dot(center, center) * 2.0;
    vignette = max(vignette, 0.3);
    
    color.rgb *= vignette;
    return color;
}

// Motion Blur Effect
fragment float4 motion_blur_effect(VertexOut in [[stage_in]],
                                  texture2d<float> inputTexture [[texture(0)]],
                                  sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    
    // Motion blur direction and samples
    float2 direction = float2(0.01, 0.0);
    int samples = 8;
    
    float4 color = float4(0.0);
    for (int i = 0; i < samples; i++) {
        float2 offset = direction * (float(i) / float(samples) - 0.5);
        color += inputTexture.sample(inputSampler, uv + offset);
    }
    
    return color / float(samples);
}

// Basic Color Adjustments
fragment float4 color_adjustments(VertexOut in [[stage_in]],
                                 texture2d<float> inputTexture [[texture(0)]],
                                 sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Enhanced contrast and saturation
    float contrast = 1.2;
    float saturation = 1.3;
    float brightness = 0.1;
    
    // Apply brightness
    color.rgb += brightness;
    
    // Apply contrast
    color.rgb = (color.rgb - 0.5) * contrast + 0.5;
    
    // Apply saturation
    float luminance = dot(color.rgb, float3(0.299, 0.587, 0.114));
    color.rgb = mix(float3(luminance), color.rgb, saturation);
    
    return color;
}

// Bloom Effect
fragment float4 bloom_effect(VertexOut in [[stage_in]],
                            texture2d<float> inputTexture [[texture(0)]],
                            sampler inputSampler [[sampler(0)]]) {
    float2 uv = in.uv;
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Extract bright areas
    float threshold = 0.8;
    float brightness = max(max(color.r, color.g), color.b);
    float bloomAmount = max(0.0, brightness - threshold);
    
    // Simple blur for bloom
    float2 texelSize = 1.0 / float2(inputTexture.get_width(), inputTexture.get_height());
    float4 bloom = float4(0.0);
    
    for (int x = -2; x <= 2; x++) {
        for (int y = -2; y <= 2; y++) {
            float2 offset = float2(float(x), float(y)) * texelSize * 3.0;
            bloom += inputTexture.sample(inputSampler, uv + offset) * bloomAmount;
        }
    }
    bloom /= 25.0;
    
    return color + bloom * 0.5;
}

