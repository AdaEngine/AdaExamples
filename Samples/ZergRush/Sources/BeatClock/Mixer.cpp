#if !defined(__wasi__)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <xaudio2.h>
#include <cstdlib>
#include <vector>
#include "BeatClock.h"

// Only used by the local replay recorder. No blocking on the game thread.
int zg_frame_request() {
    HANDLE input=GetStdHandle(STD_INPUT_HANDLE);
    DWORD available=0, len=0;
    if (!PeekNamedPipe(input,nullptr,0,nullptr,&available,nullptr)) return -1;
    if (available==0) return 0;
    char step;
    return ReadFile(input,&step,1,&len,nullptr) && len==1 && step=='+' ? 1:-1;
}

int zg_reduced_motion() {
    BOOL enabled = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&enabled,0);
    return !enabled;
}

// SAGA reads this process-local preference when it creates the Vulkan device.
// The unmodified backend ignores it. Never change system or user variables.
int zg_configure_vulkan(int serial) {
    constexpr auto key = L"SAGA_VULKAN_PIPELINING";
    if (serial) return SetEnvironmentVariableW(key, L"0") ? 0 : -1;
    wchar_t preference[2] = {};
    const DWORD size = GetEnvironmentVariableW(key, preference, 2);
    if (size == 0 && GetLastError() == ERROR_ENVVAR_NOT_FOUND)
        return SetEnvironmentVariableW(key, L"1") ? 1 : -1;
    return size == 1 && preference[0] == L'1' ? 1 : 0;
}

namespace {
    IXAudio2 *engine = nullptr;
    IXAudio2MasteringVoice *output = nullptr;
    IXAudio2SourceVoice *music = nullptr;
    IXAudio2SourceVoice *clicks = nullptr;
    constexpr UINT32 beatFrames = 19200; // 48 kHz at 150 BPM
    std::vector<uint8_t> clickTrack;
    IXAudio2SourceVoice *effects[32] = {};
    std::vector<uint8_t> clips[24];
    unsigned cursor = 0;
    bool ownsCOM = false;
    DWORD comThread = 0;
    bool create(IXAudio2SourceVoice **voice) {
        WAVEFORMATEX fmt = {WAVE_FORMAT_PCM,2,48000,192000,4,16,0};
        return SUCCEEDED(engine->CreateSourceVoice(voice, &fmt));
    }
}

int zg_open() {
    if (engine) return 1;
    // Platform termination can call exit() instead of resuming async main.
    // Stop voices before the CRT releases their backing sample vectors.
    static const int registered = std::atexit(zg_close);
    if (registered != 0) return 0;
    comThread = GetCurrentThreadId();
    ownsCOM = SUCCEEDED(CoInitializeEx(nullptr,COINIT_MULTITHREADED));
    if (FAILED(XAudio2Create(&engine)) || FAILED(engine->CreateMasteringVoice(&output)) || !create(&music)) {
        zg_close();
        return 0;
    }
    for (auto &voice : effects) if (!create(&voice)) { zg_close(); return 0; }
    return 1;
}

void zg_load(int id, const uint8_t *samples, int size) {
    if (id >= 0 && id < 24 && size > 0) clips[id].assign(samples,samples+size);
}

void zg_play(int id, float volume, float speed) {
    zg_play_stereo(id,volume,speed,1.f,1.f);
}
void zg_play_stereo(int id, float volume, float speed, float left, float right) {
    if (!engine || id<0 || id>=24 || clips[id].empty()) return;
    const bool song = id == 0 || id == 23;
    if (song) {
        if (music) music->DestroyVoice();
        music = nullptr;
        if (!create(&music)) return;
    }
    auto voice = song ? music : effects[(cursor++)%32];
    voice->Stop();
    voice->FlushSourceBuffers();
    XAUDIO2_BUFFER buf = {};
    buf.AudioBytes = static_cast<UINT32>(clips[id].size());
    buf.pAudioData = clips[id].data();
    buf.Flags = XAUDIO2_END_OF_STREAM;
    buf.LoopCount = song ? XAUDIO2_LOOP_INFINITE : 0;
    // Effects share a voice pool. Always restore the channel pair on reuse.
    const float gains[] = { left, right };
    voice->SetChannelVolumes(2, gains);
    voice->SetVolume(volume);
    voice->SetFrequencyRatio(speed);
    voice->SubmitSourceBuffer(&buf);
    voice->Start();
}
void zg_pause(int paused) {
    if (music) { if (paused) music->Stop(); else music->Start(); }
    if (paused) for (auto voice : effects) if (voice) voice->Stop();
}
void zg_volume(float gain) { if (music) music->SetVolume(gain); }
double zg_time() {
    XAUDIO2_VOICE_STATE state = {};
    if (!music) return -1;
    music->GetState(&state);
    return double(state.SamplesPlayed) / 48000.;
}
void zg_stop_clicks() {
    if (clicks) { clicks->DestroyVoice(); clicks = nullptr; }
}
int zg_clicks(int id, float volume) {
    zg_stop_clicks();
    if (!engine || id <= 0 || id >= 23 || clips[id].empty() ||
        clips[id].size() > beatFrames * 4 || !create(&clicks)) return 0;
    // Lead in with one quiet beat. The audio device schedules every click,
    // including across display stalls. Keep the paused soundtrack untouched.
    clickTrack.assign(beatFrames * 8, 0);
    memcpy(clickTrack.data() + beatFrames * 4, clips[id].data(), clips[id].size());
    XAUDIO2_BUFFER buf = {};
    buf.AudioBytes = static_cast<UINT32>(clickTrack.size());
    buf.pAudioData = clickTrack.data();
    buf.LoopBegin = beatFrames;
    buf.LoopLength = beatFrames;
    buf.LoopCount = XAUDIO2_LOOP_INFINITE;
    clicks->SetVolume(volume);
    if (FAILED(clicks->SubmitSourceBuffer(&buf)) || FAILED(clicks->Start())) {
        zg_stop_clicks();
        return 0;
    }
    return 1;
}
double zg_click_time() {
    XAUDIO2_VOICE_STATE state = {};
    if (!clicks) return -1;
    clicks->GetState(&state);
    return double(state.SamplesPlayed) / 48000.;
}
void zg_close() {
    if (engine) engine->StopEngine();
    zg_stop_clicks();
    if (music) { music->DestroyVoice(); music = nullptr; }
    for (auto &v : effects) if (v) { v->DestroyVoice(); v = nullptr; }
    if (output) { output->DestroyVoice(); output = nullptr; }
    if (engine) { engine->Release(); engine = nullptr; }
    if (ownsCOM && comThread == GetCurrentThreadId()) CoUninitialize();
    ownsCOM = false;
}
#endif
