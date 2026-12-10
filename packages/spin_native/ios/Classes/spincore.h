// SpinCore - masa tenisi topu hız/spin çekirdeği (bağımlılıksız C++17, C API).
// Kamera koordinatları: x sağ, y aşağı, z ileri. Kameraya bakan normal nz<0.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct { double cx, cy, r; } sc_ball;

// Arka plan farkıyla top bul (8-bit gri kareler, satır adımı = w). 1: bulundu, 0: yok.
int sc_detect(const uint8_t* frame, const uint8_t* bg, int w, int h, int thr, sc_ball* out);

// İki kare arası dönüş vektörü (rad/kare, kamera koordinatı). Dönüş: 1 başarılı.
int sc_estimate_rotation(const uint8_t* fa, const sc_ball* a, const uint8_t* fb, const sc_ball* b,
                         int w, int h, double max_deg, double rv_out[3], double* cost_out);

// Tüm kareler boyunca sabit dönüş varsayımıyla ortak tahmin (tek çiftten çok daha kararlı).
int sc_estimate_spin(const uint8_t* const* frames, const sc_ball* balls, int n, int w, int h,
                     double max_deg, double rv_out[3], double* cost_out);

// n adet tespitten (kare başına bir) 3B hız (m/s). 2. derece fit, orta nokta hızı.
int sc_velocity(const sc_ball* balls, int n, double fps, double f_px, double ppx, double ppy, double v_out[3]);

// ω (tur/sn, kamera koordinatı) -> rpm: topspin, yan spin, gyro. up: yukarı yön (kamera koordinatı).
void sc_decompose(const double omega_rps[3], const double v[3], const double up[3], double out_rpm[3]);
// ---- Masa düzlemi + düşüş yeri/yükseklik ---------------------------------------------------
// Masa koordinatı: u = uzunluk boyunca (0..2.74), v = genişlik boyunca (0..1.525), h = masa üstünden yükseklik (m).
typedef struct { double R[9]; double t[3]; double s; } sc_table;   // R sütunları = masa u,v,n eksenleri (kamera koordinatında)
typedef struct {
    int bounced; double t_bounce, u, v;     // masa sekmesi: zaman (s, ilk kareye göre) ve masa koordinatı (m)
    int in_table;                           // sekme masa sınırları içinde mi
    int crossed_net; double net_clear;      // ağ düzlemini (u=1.37) geçerken top merkezi - ağ üstü (m)
    double max_h;                           // yörüngedeki en yüksek top merkezi yüksekliği (m)
} sc_placement;
// n>=4 noktadan masa pozu (img_xy: piksel, tab_uv: masa koordinatı m). rms_px: yeniden izdüşüm hatası.
int sc_table_from_points(const double* img_xy, const double* tab_uv, int n, double f, double ppx, double ppy,
                         sc_table* out, double* rms_px);
void sc_to_table(const sc_table* T, const double P[3], double uvh[3]);
int sc_placement_analyze(const sc_table* T, const sc_ball* balls, int n, double fps, double f, double ppx, double ppy,
                         sc_placement* out);
#ifdef __cplusplus
}
#endif
