#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <dwmapi.h>
#include <d3d11.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>
#include <array>
#include <cstdint>
#include <cstdio>
#include <memory>
#include <stdexcept>
#include <string>

using namespace winrt;
using namespace winrt::Windows::Graphics::Capture;
using namespace winrt::Windows::Graphics::DirectX;
using SurfaceAccess = ::Windows::Graphics::DirectX::Direct3D11::IDirect3DDxgiInterfaceAccess;

namespace {
// Windows 11 added IGraphicsCaptureSession5 after SDK 22621. Its two methods
// below use the WinRT ABI from Windows.Graphics.winmd. Older systems keep the
// default capture interval and the log explicitly marks this limitation.
struct __declspec(uuid("67C0EA62-1F85-5061-925A-239BE0AC09CB")) SessionInterval : ::IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_MinUpdateInterval(int64_t*) noexcept = 0;
    virtual HRESULT STDMETHODCALLTYPE put_MinUpdateInterval(int64_t) noexcept = 0;
};

void configureCadence(const GraphicsCaptureSession& session, HWND hwnd) {
    MONITORINFOEXW monitor{};
    monitor.cbSize = sizeof(monitor);
    DEVMODEW mode{};
    mode.dmSize = sizeof(mode);
    if (GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor) &&
        EnumDisplaySettingsW(monitor.szDevice, ENUM_CURRENT_SETTINGS, &mode))
        fprintf(stderr, "Target monitor nominal refresh=%lu Hz\n", mode.dmDisplayFrequency);
    auto settings = session.try_as<SessionInterval>();
    if (settings) {
        int64_t before{}, after{};
        check_hresult(settings->get_MinUpdateInterval(&before));
        const auto hr = settings->put_MinUpdateInterval(10000); // 1 ms in 100 ns units
        check_hresult(settings->get_MinUpdateInterval(&after));
        fprintf(stderr, "WGC minimum interval default=%.3f ms effective=%.3f ms hr=0x%08x\n",
                before/10000., after/10000., unsigned(hr));
    } else {
        fprintf(stderr, "WGC default interval only. Capture rate may be limited by Windows.\n");
    }
}
void require(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

// The fixed-step pilot can face a static wall while the gun, floor or
// particles keep moving. Sample separated regions, without a frame marker.
// Reuse a three-frame ring to give the GPU time to finish the copies.
struct Sampler {
    static constexpr UINT width = 80, height = 40;
    static constexpr std::array<POINT, 4> locations{{{55,34}, {21,48}, {42,73}, {69,69}}};
    struct Slot {
        com_ptr<ID3D11Texture2D> data;
        int64_t time = 0;
    };
    com_ptr<ID3D11DeviceContext> context;
    Direct3D11::IDirect3DDevice projected{nullptr};
    std::array<Slot,3> slots;
    std::array<D3D11_BOX, locations.size()> patches{};
    unsigned read = 0, queued = 0, frames = 0, changes = 0;
    std::array<uint64_t, locations.size()> previous{};
    int64_t last = 0;

    Sampler(HWND hwnd, int w, int h) {
        RECT client{}, bounds{};
        POINT origin{};
        check_bool(GetClientRect(hwnd, &client));
        check_bool(ClientToScreen(hwnd, &origin));
        check_hresult(DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &bounds, sizeof(bounds)));
        fprintf(stderr, "WGC client=%ldx%ld frame=%dx%d patches=%zux%ux%u cursor=off",
                client.right, client.bottom, w, h, locations.size(), width, height);
        for (size_t i = 0; i < locations.size(); ++i) {
            const int x = (w == client.right ? 0 : origin.x - bounds.left) + client.right * locations[i].x/100;
            const int y = (h == client.bottom ? 0 : origin.y - bounds.top) + client.bottom * locations[i].y/100;
            require(client.right >= 480 && client.bottom >= 320 && x >= 0 && y >= 0 &&
                    x + int(width) <= w && y + int(height) <= h, "Bad client or capture dimensions");
            patches[i] = {UINT(x), UINT(y), 0, UINT(x)+width, UINT(y)+height, 1};
            fprintf(stderr, " at=%d,%d", x, y);
        }
        fprintf(stderr, "\n");
        com_ptr<ID3D11Device> device;
        check_hresult(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
            device.put(), nullptr, context.put()));
        auto dxgi = device.as<IDXGIDevice>();
        com_ptr<::IInspectable> obj;
        check_hresult(CreateDirect3D11DeviceFromDXGIDevice(dxgi.get(), obj.put()));
        projected = obj.as<Direct3D11::IDirect3DDevice>();
        D3D11_TEXTURE2D_DESC desc{};
        desc.Width = width;
        desc.Height = height * UINT(locations.size());
        desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        desc.ArraySize = desc.MipLevels = desc.SampleDesc.Count = 1;
        desc.Usage = D3D11_USAGE_STAGING;
        desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
        for (auto& s : slots) check_hresult(device->CreateTexture2D(&desc, nullptr, s.data.put()));
    }
    void consume() {
        auto& slot = slots[read];
        D3D11_MAPPED_SUBRESOURCE map{};
        check_hresult(context->Map(slot.data.get(), 0, D3D11_MAP_READ, 0, &map));
        unsigned mask = 0;
        for (unsigned i = 0; i < locations.size(); ++i) {
            uint64_t checksum = 14695981039346656037ull;
            for (unsigned y = 0; y < height; ++y) {
                auto row = reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(map.pData) + (i*height+y)*map.RowPitch);
                for (unsigned x = 0; x < width; ++x)
                    checksum = (checksum ^ (row[x] & 0x00ffffffu)) * 1099511628211ull;
            }
            if (!frames || checksum != previous[i]) mask |= 1u << i;
            previous[i] = checksum;
        }
        context->Unmap(slot.data.get(), 0);
        const bool changed = mask != 0;
        printf("%lld,%d,%u\n", static_cast<long long>(slot.time), int(changed), mask);
        ++frames;
        changes += changed;
        read = (read + 1) % slots.size();
        --queued;
    }
    void submit(const Direct3D11CaptureFrame& frame) {
        const auto timestamp = frame.SystemRelativeTime().count();
        require(timestamp > 0 && timestamp >= last, "Non-monotonic WGC clock");
        last = timestamp;
        auto& slot = slots[(read+queued) % slots.size()];
        slot.time = timestamp;
        auto surface = frame.Surface().as<SurfaceAccess>();
        com_ptr<ID3D11Texture2D> texture;
        check_hresult(surface->GetInterface(__uuidof(ID3D11Texture2D), texture.put_void()));
        for (unsigned i = 0; i < locations.size(); ++i)
            context->CopySubresourceRegion(slot.data.get(), 0, 0, i*height, 0, texture.get(), 0, &patches[i]);
        if (++queued == slots.size()) consume();
    }
};

int capture(DWORD pid, HWND hwnd) {
    handle process{OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid)};
    check_bool(bool(process));
    wchar_t image[32768], title[256]{};
    DWORD size = ARRAYSIZE(image), owner = 0;
    check_bool(QueryFullProcessImageNameW(process.get(), 0, image, &size));
    const auto name = wcsrchr(image, L'\\');
    require(name && !_wcsicmp(name+1, L"ZergRush.exe"), "Expected ZergRush.exe");
    GetWindowThreadProcessId(hwnd, &owner);
    require(owner == pid, "Window belongs to another process");
    GetWindowTextW(hwnd, title, ARRAYSIZE(title));
    require(owner == pid && IsWindowVisible(hwnd) && wcsstr(title, L"Zerg Rush"),
            "Expected the test process's visible Zerg Rush window");
    require(GraphicsCaptureSession::IsSupported(), "Windows Graphics Capture unavailable");
    auto factory = get_activation_factory<GraphicsCaptureItem, IGraphicsCaptureItemInterop>();
    GraphicsCaptureItem item{nullptr};
    check_hresult(factory->CreateForWindow(hwnd, guid_of<GraphicsCaptureItem>(), put_abi(item)));
    GetWindowThreadProcessId(hwnd, &owner);
    require(owner == pid && WaitForSingleObject(process.get(),0) == WAIT_TIMEOUT, "Target closed");
    const auto extent = item.Size();
    Sampler sampler(hwnd, extent.Width, extent.Height);
    auto pool = Direct3D11CaptureFramePool::CreateFreeThreaded(sampler.projected,
        DirectXPixelFormat::B8G8R8A8UIntNormalized, 4, extent);
    auto ready = std::make_shared<handle>(CreateEventW(nullptr, FALSE, FALSE, nullptr));
    check_bool(bool(*ready));
    const auto token = pool.FrameArrived([ready](auto const&, auto const&) noexcept { SetEvent(ready->get()); });
    auto session = pool.CreateCaptureSession(item);
    session.IsCursorCaptureEnabled(false);
    configureCadence(session, hwnd);
    puts("qpc_100ns,changed,region_mask");
    session.StartCapture();
    const HANDLE handles[] = {process.get(),ready->get()};
    for (;;) {
        const auto wait = WaitForMultipleObjects(2, handles, FALSE, 10000);
        if (wait == WAIT_OBJECT_0) break;
        require(wait == WAIT_OBJECT_0+1, "Timed out waiting for WGC frames");
        while (auto frame = pool.TryGetNextFrame()) {
            const auto content = frame.ContentSize();
            require(content.Width == extent.Width && content.Height == extent.Height, "Window resized during run");
            sampler.submit(frame);
            frame.Close();
        }
    }
    pool.FrameArrived(token);
    session.Close();
    pool.Close();
    while (sampler.queued) sampler.consume();
    fprintf(stderr,"samples=%u changed=%u same=%u\n",sampler.frames,sampler.changes,sampler.frames-sampler.changes);
    require(sampler.changes > 1, "The client patch never changed");
    return 0;
}
} // namespace

int wmain(int argc, wchar_t** argv) {
    try {
        require(argc == 3, "Usage: Display.exe PID HWND");
        SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        init_apartment(apartment_type::multi_threaded);
        return capture(std::stoul(argv[1]), reinterpret_cast<HWND>(std::stoull(argv[2],nullptr,0)));
    } catch (const hresult_error& e) {
        fprintf(stderr, "WGC error 0x%08x: %s\n",unsigned(e.code().value),to_string(e.message()).c_str());
    } catch (const std::exception& e) {
        fprintf(stderr, "Display: %s\n",e.what());
    }
    return 1;
}
