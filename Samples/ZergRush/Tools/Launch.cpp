#define WIN32_LEAN_AND_MEAN
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <string>
#include <vector>
#include <cstdio>

namespace {
HICON mark;
int scale(int n) { return MulDiv(n,GetDpiForSystem(),96); }
void title(HDC dc,int x,int y,int size,int weight,COLORREF color,const wchar_t *text) {
    HFONT face = CreateFontW(-scale(size),0,0,0,weight,FALSE,FALSE,FALSE,DEFAULT_CHARSET,
                             0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
    auto old = SelectObject(dc,face);
    SetTextColor(dc,color);
    TextOutW(dc,scale(x),scale(y),text,lstrlenW(text));
    SelectObject(dc,old);
    DeleteObject(face);
}
LRESULT CALLBACK splash(HWND window, UINT msg, WPARAM w, LPARAM l) {
    if (msg == WM_PAINT) {
        PAINTSTRUCT ps;
        auto dc = BeginPaint(window,&ps);
        RECT bounds;
        GetClientRect(window,&bounds);
        HBRUSH bg = CreateSolidBrush(RGB(13,16,22));
        FillRect(dc,&bounds,bg);
        DeleteObject(bg);
        SetBkMode(dc,TRANSPARENT);
        DrawIconEx(dc,scale(22),scale(27),mark,scale(68),scale(68),0,nullptr,DI_NORMAL);
        title(dc,110,24,30,900,RGB(244,239,231),L"ZERG RUSH");
        title(dc,112,65,16,600,RGB(255,187,59),L"Загружаем литейную");
        EndPaint(window,&ps);
        return 0;
    }
    if (msg == WM_CLOSE) { ShowWindow(window,SW_HIDE); return 0; }
    return DefWindowProcW(window,msg,w,l);
}
BOOL CALLBACK setIcon(HWND window, LPARAM pid) {
    DWORD process;
    GetWindowThreadProcessId(window,&process);
    if (process==pid && IsWindowVisible(window)) {
        auto icon = reinterpret_cast<LPARAM>(mark);
        SendMessageTimeoutW(window,WM_SETICON,ICON_BIG,icon,SMTO_ABORTIFHUNG,300,nullptr);
        SendMessageTimeoutW(window,WM_SETICON,ICON_SMALL,icon,SMTO_ABORTIFHUNG,300,nullptr);
    }
    return TRUE;
}
int error(const std::wstring &message) {
    MessageBoxW(nullptr,message.c_str(),L"Zerg Rush",MB_ICONERROR|MB_OK);
    return 1;
}
bool ready(const std::wstring &path) {
    HANDLE h = CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,
                          nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
    if (h==INVALID_HANDLE_VALUE) return false;
    char data[16385] = {};
    DWORD n = 0;
    ReadFile(h,data,sizeof(data)-1,&n,nullptr);
    CloseHandle(h);
    return strstr(data,"READY frames=")!=nullptr;
}
}

int WINAPI wWinMain(HINSTANCE app,HINSTANCE,LPWSTR arguments,int) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    wchar_t buffer[32768] = {};
    if (!GetModuleFileNameW(nullptr,buffer,32768)) return 1;
    std::wstring folder = buffer;
    folder.resize(folder.rfind(L'\\'));
    std::wstring play = folder+L"\\Play";
    std::wstring binary = play+L"\\ZergRush.exe";
    if (GetFileAttributesW(binary.c_str())==INVALID_FILE_ATTRIBUTES ||
        GetFileAttributesW((play+L"\\Assets\\Choir.wav").c_str())==INVALID_FILE_ATTRIBUTES) {
        return error(L"Не удалось найти игру. Проверь, что папка Play лежит рядом с Zerg Rush.exe.");
    }
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA",buffer,32768);
    std::wstring profile = n > 0 && n < 32768 ? std::wstring(buffer)+L"\\ZergRush" : folder;
    CreateDirectoryW(profile.c_str(),nullptr);
    std::wstring path = profile+L"\\latest.log";
    SECURITY_ATTRIBUTES security = {sizeof(security),nullptr,TRUE};
    auto log = CreateFileW(path.c_str(),GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,
                           &security,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    if (log==INVALID_HANDLE_VALUE) {
        GetTempPathW(32768,buffer);
        path=std::wstring(buffer)+L"ZergRush-"+std::to_wstring(GetCurrentProcessId())+L".log";
        log=CreateFileW(path.c_str(),GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,
                        &security,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    }
    if (log==INVALID_HANDLE_VALUE) return error(L"Нет доступа к папке для журнала запуска.");
    mark=static_cast<HICON>(LoadImageW(app,MAKEINTRESOURCE(1),IMAGE_ICON,scale(68),scale(68),LR_DEFAULTCOLOR));
    WNDCLASSW cls = {};
    cls.hInstance=app;
    cls.hCursor=LoadCursorW(nullptr,IDC_APPSTARTING);
    cls.hIcon=mark;
    cls.lpszClassName=L"ZGStartup";
    cls.lpfnWndProc=splash;
    RegisterClassW(&cls);
    HWND status=CreateWindowExW(WS_EX_TOOLWINDOW,cls.lpszClassName,L"Литейная",WS_POPUP,
        (GetSystemMetrics(SM_CXSCREEN)-scale(380))/2,(GetSystemMetrics(SM_CYSCREEN)-scale(126))/2,
        scale(380),scale(126),nullptr,nullptr,app,nullptr);
    ShowWindow(status,SW_SHOWNOACTIVATE);
    UpdateWindow(status);

    auto input=CreateFileW(L"NUL",GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,&security,OPEN_EXISTING,0,nullptr);
    STARTUPINFOW startup = {};
    startup.cb=sizeof(startup);
    startup.dwFlags=STARTF_USESTDHANDLES;
    startup.hStdInput=input;
    startup.hStdOutput=log;
    startup.hStdError=log;
    PROCESS_INFORMATION process = {};
    std::wstring params=L"\""+binary+L"\" "+arguments;
    BOOL launched=CreateProcessW(binary.c_str(),params.data(),nullptr,nullptr,TRUE,CREATE_NO_WINDOW,
                                 nullptr,play.c_str(),&startup,&process);
    CloseHandle(log);
    CloseHandle(input);
    if (!launched) {
        DestroyWindow(status);
        return error(L"Не удалось запустить Play\\ZergRush.exe. Проверь наличие файлов в папке Play.");
    }
    CloseHandle(process.hThread);
    const auto start=GetTickCount64();
    while (WaitForSingleObject(process.hProcess,60)==WAIT_TIMEOUT) {
        MSG m;
        while (PeekMessageW(&m,nullptr,0,0,PM_REMOVE)) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
        if (ready(path) || GetTickCount64()-start>30000) {
            EnumWindows(setIcon,process.dwProcessId);
            break;
        }
    }
    DestroyWindow(status);
    WaitForSingleObject(process.hProcess,INFINITE);
    DWORD code=0;
    GetExitCodeProcess(process.hProcess,&code);
    CloseHandle(process.hProcess);
    DestroyIcon(mark);
    if (code) {
        return error(L"Игра завершилась с ошибкой. Проверь драйвер Vulkan и файлы игры.\n\nЖурнал запуска\n"+path);
    }
    return 0;
}
