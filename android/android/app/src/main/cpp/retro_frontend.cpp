// Minimal Libretro-Frontend (Software-Renderer) für MidoArcadia.
// Lädt einen Libretro-Core per dlopen, rendert Frames auf eine ANativeWindow (RGBA8888),
// puffert Audio für Kotlin/AudioTrack und meldet Eingaben (Touch/Gamepad aus Kotlin).
// Bewusst klein und defensiv gehalten: Fehler werden als Strings an Kotlin zurückgegeben.
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <jni.h>
#include <dlfcn.h>
#include <pthread.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "libretro.h"

static void *g_handle = nullptr;
static retro_init_t p_init = nullptr;
static retro_deinit_t p_deinit = nullptr;
static retro_set_environment_t p_set_env = nullptr;
static retro_set_video_refresh_t p_set_video = nullptr;
static retro_set_audio_sample_batch_t p_set_audio_batch = nullptr;
static retro_set_input_state_t p_set_input_state = nullptr;
static retro_get_system_info_t p_get_sysinfo = nullptr;
static retro_get_system_av_info_t p_get_avinfo = nullptr;
static retro_load_game_t p_load_game = nullptr;
static retro_unload_game_t p_unload_game = nullptr;
static retro_run_t p_run = nullptr;
static retro_serialize_size_t_t p_ser_size = nullptr;
static retro_serialize_t p_serialize = nullptr;
static retro_unserialize_t p_unserialize = nullptr;
static retro_get_memory_data_t p_mem_data = nullptr;
static retro_get_memory_size_t p_mem_size = nullptr;

static ANativeWindow *g_window = nullptr;
static enum retro_pixel_format g_pixel_format = RETRO_PIXEL_FORMAT_RGB565;
static bool g_game_loaded = false;
static std::vector<unsigned char> g_rom_data;
static std::string g_rom_path;
static double g_fps = 60.0;
static double g_sample_rate = 44100.0;
static unsigned g_frame_w = 0;
static unsigned g_frame_h = 0;

static uint16_t g_buttons = 0;
static int16_t g_analog[4] = {0, 0, 0, 0};

// Audio-Ringpuffer (Single Producer: Core-Run-Thread, Consumer: Kotlin-Pump)
static pthread_mutex_t g_audio_mutex = PTHREAD_MUTEX_INITIALIZER;
static const size_t AUDIO_RING = 65536;
static std::vector<int16_t> g_ring(AUDIO_RING);
static size_t g_ring_head = 0; // write
static size_t g_ring_tail = 0; // read

static void audio_push(const int16_t *data, size_t frames) {
  pthread_mutex_lock(&g_audio_mutex);
  for (size_t i = 0; i < frames * 2; i++) {
    size_t next = (g_ring_head + 1) % AUDIO_RING;
    if (next == g_ring_tail) break; // voll: älteste Fixes verwerfen wir nicht, wir stoppen
    g_ring[g_ring_head] = data[i];
    g_ring_head = next;
  }
  pthread_mutex_unlock(&g_audio_mutex);
}

static bool env_cb(unsigned cmd, void *data) {
  switch (cmd) {
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
      if (!data) return false;
      enum retro_pixel_format fmt = *(enum retro_pixel_format *)data;
      if (fmt == RETRO_PIXEL_FORMAT_XRGB8888 || fmt == RETRO_PIXEL_FORMAT_RGB565 ||
          fmt == RETRO_PIXEL_FORMAT_0RGB1555) {
        g_pixel_format = fmt;
        return true;
      }
      return false;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
      if (data) *(bool *)data = false;
      return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE:
      if (data) ((struct retro_variable *)data)->value = nullptr;
      return true;
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO:
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTIONS:
    case RETRO_ENVIRONMENT_SET_AUDIO_VIDEO_ENABLED:
      return true;
    default:
      return false;
  }
}

static void video_cb(const void *data, unsigned width, unsigned height, size_t pitch) {
  if (!g_window || !data || width == 0 || height == 0) return;
  if ((const void *)(uintptr_t)-1 == data) return; // RETRO_VIDEO_FRAME_ITERATION
  if (width != g_frame_w || height != g_frame_h) {
    g_frame_w = width;
    g_frame_h = height;
    ANativeWindow_setBuffersGeometry(g_window, (int32_t)width, (int32_t)height, WINDOW_FORMAT_RGBA_8888);
  }
  ANativeWindow_Buffer buf;
  if (ANativeWindow_lock(g_window, &buf, nullptr) != 0) return;
  const unsigned w = buf.width < (int32_t)width ? buf.width : width;
  const unsigned h = buf.height < (int32_t)height ? buf.height : height;
  uint8_t *dst = (uint8_t *)buf.bits;
  const int dst_stride_px = buf.stride;
  for (unsigned y = 0; y < h; y++) {
    uint8_t *drow = dst + (size_t)y * dst_stride_px * 4;
    if (g_pixel_format == RETRO_PIXEL_FORMAT_XRGB8888) {
      const uint32_t *srow = (const uint32_t *)((const uint8_t *)data + (size_t)y * pitch);
      for (unsigned x = 0; x < w; x++) {
        uint32_t v = srow[x];
        uint8_t *d = drow + (size_t)x * 4;
        d[0] = (uint8_t)((v >> 16) & 0xFF);
        d[1] = (uint8_t)((v >> 8) & 0xFF);
        d[2] = (uint8_t)(v & 0xFF);
        d[3] = 0xFF;
      }
    } else if (g_pixel_format == RETRO_PIXEL_FORMAT_RGB565) {
      const uint16_t *srow = (const uint16_t *)((const uint8_t *)data + (size_t)y * pitch);
      for (unsigned x = 0; x < w; x++) {
        uint16_t v = srow[x];
        uint8_t *d = drow + (size_t)x * 4;
        d[0] = (uint8_t)(((v >> 11) & 0x1F) << 3);
        d[1] = (uint8_t)(((v >> 5) & 0x1F) << 3);
        d[2] = (uint8_t)((v & 0x1F) << 3);
        d[3] = 0xFF;
      }
    } else { // 0RGB1555
      const uint16_t *srow = (const uint16_t *)((const uint8_t *)data + (size_t)y * pitch);
      for (unsigned x = 0; x < w; x++) {
        uint16_t v = srow[x];
        uint8_t *d = drow + (size_t)x * 4;
        d[0] = (uint8_t)(((v >> 10) & 0x1F) << 3);
        d[1] = (uint8_t)(((v >> 5) & 0x1F) << 3);
        d[2] = (uint8_t)((v & 0x1F) << 3);
        d[3] = 0xFF;
      }
    }
  }
  ANativeWindow_unlockAndPost(g_window);
}

static size_t audio_batch_cb(const int16_t *data, size_t frames) {
  if (data && frames) audio_push(data, frames);
  return frames;
}

static void audio_sample_cb(int16_t left, int16_t right) {
  int16_t pair[2] = {left, right};
  audio_push(pair, 1);
}

static void input_poll_cb(void) {}

static int16_t input_state_cb(unsigned port, unsigned device, unsigned index, unsigned id) {
  (void)port;
  if (device == RETRO_DEVICE_JOYPAD) {
    if (id < 16 && (g_buttons & (uint16_t)(1u << id))) return 1;
    return 0;
  }
  if (device == RETRO_DEVICE_ANALOG) {
    if (index <= 1 && id <= 1) return g_analog[index * 2 + id];
    return 0;
  }
  return 0;
}

static void *sym(const char *name) { return dlsym(g_handle, name); }

static jstring make_string(JNIEnv *env, const std::string &s) {
  return env->NewStringUTF(s.c_str());
}

extern "C" {

JNIEXPORT jstring JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeLoadCore(
    JNIEnv *env, jobject thiz, jstring path_j) {
  (void)thiz;
  const char *path = env->GetStringUTFChars(path_j, nullptr);
  if (g_handle) { dlclose(g_handle); g_handle = nullptr; }
  g_handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (!g_handle) {
    const char *err = dlerror();
    std::string msg = std::string("dlopen fehlgeschlagen: ") + (err ? err : "?");
    env->ReleaseStringUTFChars(path_j, path);
    return make_string(env, msg);
  }
  env->ReleaseStringUTFChars(path_j, path);
  p_init = (retro_init_t)sym("retro_init");
  p_deinit = (retro_deinit_t)sym("retro_deinit");
  p_set_env = (retro_set_environment_t)sym("retro_set_environment");
  p_set_video = (retro_set_video_refresh_t)sym("retro_set_video_refresh");
  p_set_audio_batch = (retro_set_audio_sample_batch_t)sym("retro_set_audio_sample_batch");
  p_get_sysinfo = (retro_get_system_info_t)sym("retro_get_system_info");
  p_get_avinfo = (retro_get_system_av_info_t)sym("retro_get_system_av_info");
  p_load_game = (retro_load_game_t)sym("retro_load_game");
  p_unload_game = (retro_unload_game_t)sym("retro_unload_game");
  p_run = (retro_run_t)sym("retro_run");
  p_ser_size = (retro_serialize_size_t_t)sym("retro_serialize_size");
  p_serialize = (retro_serialize_t)sym("retro_serialize");
  p_unserialize = (retro_unserialize_t)sym("retro_unserialize");
  p_mem_data = (retro_get_memory_data_t)sym("retro_get_memory_data");
  p_mem_size = (retro_get_memory_size_t)sym("retro_get_memory_size");

  auto set_audio_sample = (retro_set_audio_sample_t)sym("retro_set_audio_sample");
  auto set_input_poll = (retro_set_input_poll_t)sym("retro_set_input_poll");
  p_set_input_state = (retro_set_input_state_t)sym("retro_set_input_state");

  if (!p_init || !p_set_env || !p_set_video || !p_load_game || !p_run) {
    dlclose(g_handle); g_handle = nullptr;
    return make_string(env, "Core-Symbole fehlen (kein gültiger Libretro-Core)");
  }
  p_set_env(env_cb);
  p_set_video(video_cb);
  if (set_audio_sample) set_audio_sample(audio_sample_cb);
  if (p_set_audio_batch) p_set_audio_batch(audio_batch_cb);
  if (set_input_poll) set_input_poll(input_poll_cb);
  if (p_set_input_state) p_set_input_state(input_state_cb);
  p_init();
  if (p_get_avinfo) {
    struct retro_system_av_info av;
    memset(&av, 0, sizeof(av));
    p_get_avinfo(&av);
    if (av.timing.fps > 0) g_fps = av.timing.fps;
    if (av.timing.sample_rate > 0) g_sample_rate = av.timing.sample_rate;
  }
  g_pixel_format = RETRO_PIXEL_FORMAT_RGB565;
  g_game_loaded = false;
  return make_string(env, "");
}

JNIEXPORT jstring JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeLoadGame(
    JNIEnv *env, jobject thiz, jstring path_j) {
  (void)thiz;
  if (!g_handle || !p_load_game) return make_string(env, "kein Core geladen");
  const char *path = env->GetStringUTFChars(path_j, nullptr);
  g_rom_path = path;
  FILE *f = fopen(path, "rb");
  if (!f) {
    env->ReleaseStringUTFChars(path_j, path);
    return make_string(env, "ROM-Datei nicht lesbar");
  }
  fseek(f, 0, SEEK_END);
  long size = ftell(f);
  fseek(f, 0, SEEK_SET);
  g_rom_data.assign(size > 0 ? (size_t)size : 0, 0);
  if (size > 0 && fread(g_rom_data.data(), 1, (size_t)size, f) != (size_t)size) {
    fclose(f);
    env->ReleaseStringUTFChars(path_j, path);
    return make_string(env, "ROM-Datei unvollständig gelesen");
  }
  fclose(f);
  struct retro_game_info info;
  memset(&info, 0, sizeof(info));
  info.path = g_rom_path.c_str();
  info.data = g_rom_data.data();
  info.size = g_rom_data.size();
  info.meta = nullptr;
  bool ok = p_load_game(&info);
  env->ReleaseStringUTFChars(path_j, path);
  g_game_loaded = ok;
  if (!ok) return make_string(env, "retro_load_game fehlgeschlagen (Datei/Core/BIOS prüfen)");
  if (p_get_avinfo) {
    struct retro_system_av_info av;
    memset(&av, 0, sizeof(av));
    p_get_avinfo(&av);
    if (av.timing.fps > 0) g_fps = av.timing.fps;
    if (av.timing.sample_rate > 0) g_sample_rate = av.timing.sample_rate;
  }
  return make_string(env, "");
}

JNIEXPORT void JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeAttachSurface(
    JNIEnv *env, jobject thiz, jobject surface) {
  (void)thiz;
  if (g_window) ANativeWindow_release(g_window);
  g_window = ANativeWindow_fromSurface(env, surface);
  g_frame_w = 0;
  g_frame_h = 0;
}

JNIEXPORT void JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeDetachSurface(
    JNIEnv *env, jobject thiz) {
  (void)env; (void)thiz;
  if (g_window) { ANativeWindow_release(g_window); g_window = nullptr; }
}

JNIEXPORT void JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeRunFrame(JNIEnv *env, jobject thiz) {
  (void)env; (void)thiz;
  if (g_game_loaded && p_run) p_run();
}

JNIEXPORT void JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeSetButtons(JNIEnv *env, jobject thiz, jint mask) {
  (void)env; (void)thiz;
  g_buttons = (uint16_t)mask;
}

JNIEXPORT void JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeSetAnalog(JNIEnv *env, jobject thiz, jint index, jint value) {
  (void)env; (void)thiz;
  if (index >= 0 && index < 4) g_analog[index] = (int16_t)value;
}

JNIEXPORT jint JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativePumpAudio(
    JNIEnv *env, jobject thiz, jshortArray out, jint max_frames) {
  (void)thiz;
  if (max_frames <= 0) return 0;
  std::vector<int16_t> tmp;
  tmp.reserve((size_t)max_frames * 2);
  pthread_mutex_lock(&g_audio_mutex);
  size_t frames = 0;
  while (frames < (size_t)max_frames && g_ring_tail != g_ring_head) {
    tmp.push_back(g_ring[g_ring_tail]);
    g_ring_tail = (g_ring_tail + 1) % AUDIO_RING;
    frames++;
  }
  pthread_mutex_unlock(&g_audio_mutex);
  size_t pairs = tmp.size() / 2;
  if (pairs > 0) env->SetShortArrayRegion(out, 0, (jsize)tmp.size(), tmp.data());
  return (jint)pairs;
}

JNIEXPORT jboolean JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeSaveState(
    JNIEnv *env, jobject thiz, jstring path_j) {
  (void)thiz;
  if (!g_game_loaded || !p_ser_size || !p_serialize) return JNI_FALSE;
  size_t size = p_ser_size();
  if (size == 0) return JNI_FALSE;
  void *buf = malloc(size);
  if (!buf) return JNI_FALSE;
  bool ok = p_serialize(buf, size);
  if (ok) {
    const char *path = env->GetStringUTFChars(path_j, nullptr);
    FILE *f = fopen(path, "wb");
    if (f) { fwrite(buf, 1, size, f); fclose(f); }
    env->ReleaseStringUTFChars(path_j, path);
  }
  free(buf);
  return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeLoadState(
    JNIEnv *env, jobject thiz, jstring path_j) {
  (void)thiz;
  if (!g_game_loaded || !p_unserialize) return JNI_FALSE;
  const char *path = env->GetStringUTFChars(path_j, nullptr);
  FILE *f = fopen(path, "rb");
  if (!f) { env->ReleaseStringUTFChars(path_j, path); return JNI_FALSE; }
  fseek(f, 0, SEEK_END);
  long size = ftell(f);
  fseek(f, 0, SEEK_SET);
  std::vector<unsigned char> buf(size > 0 ? (size_t)size : 0);
  bool ok = size > 0 && fread(buf.data(), 1, (size_t)size, f) == (size_t)size && p_unserialize(buf.data(), (size_t)size);
  fclose(f);
  env->ReleaseStringUTFChars(path_j, path);
  return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeSaveSram(
    JNIEnv *env, jobject thiz, jstring path_j) {
  (void)thiz;
  if (!p_mem_data || !p_mem_size) return JNI_FALSE;
  void *data = p_mem_data(RETRO_MEMORY_SAVE_RAM);
  size_t size = p_mem_size(RETRO_MEMORY_SAVE_RAM);
  if (!data || size == 0) return JNI_FALSE;
  const char *path = env->GetStringUTFChars(path_j, nullptr);
  FILE *f = fopen(path, "wb");
  bool ok = false;
  if (f) { ok = fwrite(data, 1, size, f) == size; fclose(f); }
  env->ReleaseStringUTFChars(path_j, path);
  return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeLoadSram(
    JNIEnv *env, jobject thiz, jstring path_j) {
  (void)thiz;
  if (!p_mem_data || !p_mem_size) return JNI_FALSE;
  void *data = p_mem_data(RETRO_MEMORY_SAVE_RAM);
  size_t size = p_mem_size(RETRO_MEMORY_SAVE_RAM);
  if (!data || size == 0) return JNI_FALSE;
  const char *path = env->GetStringUTFChars(path_j, nullptr);
  FILE *f = fopen(path, "rb");
  bool ok = false;
  if (f) {
    size_t to_read = size;
    ok = fread(data, 1, to_read, f) == to_read;
    fclose(f);
  }
  env->ReleaseStringUTFChars(path_j, path);
  return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jdouble JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeSampleRate(JNIEnv *env, jobject thiz) {
  (void)env; (void)thiz;
  return (jdouble)g_sample_rate;
}

JNIEXPORT jdouble JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeFps(JNIEnv *env, jobject thiz) {
  (void)env; (void)thiz;
  return (jdouble)g_fps;
}

JNIEXPORT void JNICALL Java_com_midoarcadia_app_RetroPlayerActivity_nativeUnload(JNIEnv *env, jobject thiz) {
  (void)env; (void)thiz;
  if (g_game_loaded && p_unload_game) p_unload_game();
  g_game_loaded = false;
  if (p_deinit) p_deinit();
  p_init = nullptr; p_deinit = nullptr; p_run = nullptr;
  if (g_handle) { dlclose(g_handle); g_handle = nullptr; }
  g_rom_data.clear();
  g_rom_data.shrink_to_fit();
}

} // extern "C"
