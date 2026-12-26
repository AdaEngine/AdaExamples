#include <chrono>
#include <vector>
#include <thread>
#include <iostream>
#include <fstream>
#include <iterator>
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "BeatClock.h"

int main() {
    // Exercise only this process's settings. A caller's explicit choice is
    // kept, except for the command-line serial / timestamp override.
    constexpr auto key = L"SAGA_VULKAN_PIPELINING";
    SetEnvironmentVariableW(key, nullptr);
    if (zg_configure_vulkan(0) != 1) return 2;
    if (!SetEnvironmentVariableW(key, L"0") || zg_configure_vulkan(0) != 0) return 3;
    if (!SetEnvironmentVariableW(key, L"1") || zg_configure_vulkan(1) != 0) return 4;
    wchar_t preference[2] = {};
    if (GetEnvironmentVariableW(key, preference, 2) != 1 || preference[0] != L'0') return 5;
    std::cout << "PASS Vulkan launch preference, inherited setting, serial override" << std::endl;
    std::ifstream file("Assets/Choir.wav",std::ios::binary);
    std::vector<uint8_t> data{std::istreambuf_iterator<char>(file),{}};
    if (!zg_open() || data.size() < 45) return 1;
    zg_load(0,data.data()+44,int(data.size()-44));
    zg_play(0,0,1);
    using namespace std::chrono_literals;
    std::this_thread::sleep_for(600ms);
    zg_pause(1);
    std::this_thread::sleep_for(50ms);
    auto a = zg_time();
    std::ifstream tick("Assets/tick.wav",std::ios::binary);
    std::vector<uint8_t> pulse{std::istreambuf_iterator<char>(tick),{}};
    if (pulse.size() <= 44) return 1;
    zg_load(15,pulse.data()+44,int(pulse.size()-44));
    if (!zg_clicks(15,0)) return 1;
    std::this_thread::sleep_for(1250ms);
    auto clicks = zg_click_time();
    zg_stop_clicks();
    auto b = zg_time();
    zg_pause(0);
    std::this_thread::sleep_for(250ms);
    auto c = zg_time();
    zg_load(23,data.data()+44,int(data.size()-44));
    zg_play(23,0,1);
    auto d = zg_time();
    std::this_thread::sleep_for(180ms);
    auto e = zg_time();
    zg_close();
    std::cout << "Music clock seconds " << a << " paused " << b << " resumed " << c << " restarted " << d
              << " advanced " << e << " clicks " << clicks << std::endl;
    return a > .3 && a == b && c > b+.1 && d < .1 && e > d+.1 && clicks > 1.14 ? 0 : 1;
}
