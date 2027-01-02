// Small Win32 shell for the shared Zig instrument and Nearby controller.
// No web server, separate session, input capture or audio streaming.
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#define WIN32_LEAN_AND_MEAN
#define UNICODE
#define _UNICODE
#include <winsock2.h>
#include <windows.h>
#include <stdint.h>
#include <stdlib.h>

extern int tablet_random(unsigned char *, uint32_t);
extern void sym_tablet_pointer(void *, uint32_t, double, double, uint32_t);
extern void sym_tablet_release(void *);
extern int sym_tablet_audio_lost(void *);
extern int sym_tablet_tick(void *);
extern void sym_tablet_paint(void *, uint32_t, uint32_t, uint32_t *);

static int networking;
static LARGE_INTEGER frequency;

uint64_t tablet_now(void) {
    LARGE_INTEGER counter;
    QueryPerformanceCounter(&counter);
    uint64_t n = counter.QuadPart, hz = frequency.QuadPart;
    return n / hz * 1000000000ULL + n % hz * 1000000000ULL / hz;
}

// An installation-local random ID and pairing seed, independent of any
// user account details, device names or hardware identifiers.
int tablet_begin(unsigned char *seed) {
    QueryPerformanceFrequency(&frequency);
    WSADATA data;
    if (WSAStartup(MAKEWORD(2,2), &data)) return 0;
    networking = 1;
    HKEY key;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Symbiosis\\Tablet", 0, NULL,
                        0, KEY_QUERY_VALUE | KEY_SET_VALUE, NULL, &key, NULL)) return 0;
    DWORD type, size = 20;
    LSTATUS result = RegQueryValueExW(key, L"Pairing", NULL, &type, seed, &size);
    int ready = result == ERROR_SUCCESS && type == REG_BINARY && size == 20;
    if (!ready && result == ERROR_FILE_NOT_FOUND && tablet_random(seed, 20)) {
        ready = RegSetValueExW(key, L"Pairing", 0, REG_BINARY, seed, 20) == ERROR_SUCCESS;
    }
    RegCloseKey(key);
    return ready;
}

void tablet_finish(void) {
    if (networking) WSACleanup();
}

typedef struct {
    void *tablet;
    uint32_t *pixels;
    int width, height;
    int client_w, client_h;
    void *audio;
    int dirty, pending_resize;
} Surface;

static void resize(Surface *s, HWND hwnd) {
    RECT r;
    GetClientRect(hwnd, &r);
    int w = r.right, h = r.bottom;
    if (w == s->client_w && h == s->client_h) return;
    sym_tablet_release(s->tablet);
    s->pending_resize = 1;
    s->client_w = w;
    s->client_h = h;
    s->width = s->height = 0;
    if (w < 240 || h < 280) return;
    // Bound screen memory on high-DPI displays. Map fingers through the
    // very same dimensions that StretchDIBits will use for this frame.
    if (w > 2048 || h > 2048) {
        int extent = w > h ? w : h;
        w = MulDiv(w, 2048, extent);
        h = MulDiv(h, 2048, extent);
    }
    w = max(240, w);
    h = max(280, h);
    uint32_t *p = realloc(s->pixels, (size_t)w * h * sizeof(*p));
    if (!p) return;
    s->pixels = p;
    s->width = w;
    s->height = h;
    s->dirty = 1;
    InvalidateRect(hwnd, NULL, FALSE);
}

static void draw(Surface *s, HWND hwnd) {
    PAINTSTRUCT ps;
    HDC dc = BeginPaint(hwnd, &ps);
    if (s->width && s->height) {
        if (s->dirty) {
            sym_tablet_paint(s->tablet, s->width, s->height, s->pixels);
            s->dirty = 0;
            s->pending_resize = 0;
        }
        BITMAPINFO info = {0};
        info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth = s->width;
        info.bmiHeader.biHeight = -s->height;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        info.bmiHeader.biCompression = BI_RGB;
        StretchDIBits(dc, 0, 0, s->client_w, s->client_h, 0, 0, s->width, s->height,
                      s->pixels, &info, DIB_RGB_COLORS, SRCCOPY);
    } else {
        FillRect(dc, &ps.rcPaint, GetStockObject(BLACK_BRUSH));
    }
    EndPaint(hwnd, &ps);
}

static LRESULT CALLBACK window(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    Surface *s = (Surface *)GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    if (msg == WM_NCCREATE) {
        s = (Surface *)((CREATESTRUCTW *)lp)->lpCreateParams;
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, (LONG_PTR)s);
    }
    if (!s) return DefWindowProcW(hwnd, msg, wp, lp);
    switch (msg) {
    case WM_TIMER:
        if (s->audio && sym_tablet_audio_lost(s->audio)) {
            s->audio = NULL;
            SetWindowTextW(hwnd, L"Symbiosis Tablet (local audio lost - reopen to reconnect)");
        }
        if (sym_tablet_tick(s->tablet) && !IsIconic(hwnd)) {
            s->dirty = 1;
            InvalidateRect(hwnd, NULL, FALSE);
        }
        return 0;
    case WM_SIZE:
        resize(s, hwnd);
        return 0;
    case WM_DPICHANGED: {
        RECT *r = (RECT *)lp;
        SetWindowPos(hwnd, NULL, r->left, r->top, r->right - r->left,
                     r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
        return 0;
    }
    case WM_GETMINMAXINFO:
        ((MINMAXINFO *)lp)->ptMinTrackSize = (POINT){360, 420};
        return 0;
    case WM_PAINT:
        draw(s, hwnd);
        return 0;
    case WM_ERASEBKGND:
        return 1;
    case WM_POINTERDOWN:
    case WM_POINTERUPDATE:
    case WM_POINTERUP:
    case WM_POINTERCAPTURECHANGED: {
        UINT32 id = GET_POINTERID_WPARAM(wp);
        POINTER_INFO pi;
        if (msg == WM_POINTERUP || msg == WM_POINTERCAPTURECHANGED) {
            sym_tablet_pointer(s->tablet, id, 0, 0, msg == WM_POINTERUP ? 2 : 3);
            return 0;
        }
        if (!GetPointerInfo(id, &pi) || (pi.pointerFlags & POINTER_FLAG_CANCELED)) {
            sym_tablet_pointer(s->tablet, id, 0, 0, 3);
            return 0;
        }
        // Resize ends old touches. Accept new ones only after painting the new layout.
        if (!(pi.pointerFlags & POINTER_FLAG_INCONTACT) || s->pending_resize || !s->width || !s->height) return 0;
        POINT at = pi.ptPixelLocation;
        if (!ScreenToClient(hwnd, &at)) return 0;
        sym_tablet_pointer(s->tablet, id, (double)at.x * s->width / s->client_w,
                           (double)at.y * s->height / s->client_h, msg == WM_POINTERDOWN ? 0 : 1);
        return 0;
    }
    case WM_CANCELMODE:
    case WM_KILLFOCUS:
        sym_tablet_release(s->tablet);
        break;
    case WM_ACTIVATEAPP:
        if (!wp) sym_tablet_release(s->tablet);
        break;
    case WM_POWERBROADCAST:
        if (wp == PBT_APMSUSPEND) sym_tablet_release(s->tablet);
        return TRUE;
    case WM_DESTROY:
        KillTimer(hwnd, 1);
        sym_tablet_release(s->tablet);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

void tablet_run(void *tablet, void *audio, int network) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    EnableMouseInPointer(TRUE);
    WNDCLASSW cls = {0};
    cls.lpfnWndProc = window;
    cls.hCursor = LoadCursorW(NULL, IDC_ARROW);
    cls.hInstance = GetModuleHandleW(NULL);
    cls.lpszClassName = L"SymbiosisTablet";
    if (!RegisterClassW(&cls)) return;
    Surface s = {.tablet = tablet, .audio = audio};
    const wchar_t *title = audio ? (network ? L"Symbiosis Tablet" : L"Symbiosis Tablet (local only)")
                                 : L"Symbiosis Tablet (local audio unavailable)";
    HWND hwnd = CreateWindowExW(0, cls.lpszClassName, title, WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT, CW_USEDEFAULT, 1120, 820, NULL, NULL, cls.hInstance, &s);
    if (hwnd && SetTimer(hwnd, 1, 16, NULL)) {
        ShowWindow(hwnd, SW_SHOW);
        MSG msg;
        while (GetMessageW(&msg, NULL, 0, 0) > 0) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    if (hwnd && IsWindow(hwnd)) DestroyWindow(hwnd);
    free(s.pixels);
    UnregisterClassW(cls.lpszClassName, cls.hInstance);
}
