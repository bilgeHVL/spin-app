#include "spincore.h"
#include <vector>
#include <cmath>
#include <algorithm>
#include <numeric>
#include <cstring>
using std::vector;
static const double BALL_D = 0.040;
typedef double M3[9];

// ------------------------------------------------------------ tespit
int sc_detect(const uint8_t* f, const uint8_t* bg, int w, int h, int thr, sc_ball* out) {
    vector<uint8_t> m(size_t(w) * h, 0), dil(size_t(w) * h, 0);
    for (size_t i = 0; i < m.size(); i++) m[i] = std::abs(int(f[i]) - int(bg[i])) > thr;
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {   // 3x3 genişletme (bağlantı için)
        size_t i = size_t(y) * w + x;
        if (m[i]) for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) dil[i + dy * w + dx] = 1;
    }
    vector<int> lab(size_t(w) * h, 0); vector<int> st; int bestL = 0; long bestN = 0, L = 0;
    for (size_t s = 0; s < dil.size(); s++) {
        if (!dil[s] || lab[s]) continue;
        L++; long n = 0; st.assign(1, int(s)); lab[s] = L;
        while (!st.empty()) {
            int i = st.back(); st.pop_back(); if (m[i]) n++;
            int x = i % w, y = i / w;
            for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                int xx = x + dx, yy = y + dy; if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
                int j = yy * w + xx; if (dil[j] && !lab[j]) { lab[j] = L; st.push_back(j); }
            }
        }
        if (n > bestN) { bestN = n; bestL = L; }
    }
    if (bestN < 30) return 0;
    // topu dışbükey say: satır bazında [xmin,xmax] aralığıyla delikleri doldur
    double A = 0, sx = 0, sy = 0;
    for (int y = 0; y < h; y++) {
        int x0 = -1, x1 = -1;
        for (int x = 0; x < w; x++) if (m[size_t(y) * w + x] && lab[size_t(y) * w + x] == bestL) { if (x0 < 0) x0 = x; x1 = x; }
        if (x0 < 0) continue;
        double n = x1 - x0 + 1; A += n; sy += n * y; sx += n * (x0 + x1) / 2.0;
    }
    out->cx = sx / A + 0.5; out->cy = sy / A + 0.5; out->r = std::sqrt(A / M_PI);
    return 1;
}

// ------------------------------------------------------------ hız
static bool solve3(double a[3][4]) {
    for (int i = 0; i < 3; i++) {
        int p = i; for (int r = i + 1; r < 3; r++) if (std::fabs(a[r][i]) > std::fabs(a[p][i])) p = r;
        if (std::fabs(a[p][i]) < 1e-18) return false;
        for (int c = 0; c < 4; c++) std::swap(a[i][c], a[p][c]);
        for (int r = 0; r < 3; r++) if (r != i) { double k = a[r][i] / a[i][i]; for (int c = i; c < 4; c++) a[r][c] -= k * a[i][c]; }
    }
    for (int i = 0; i < 3; i++) a[i][3] /= a[i][i];
    return true;
}
int sc_velocity(const sc_ball* b, int n, double fps, double f, double px, double py, double v[3]) {
    if (n < 4) return 0;
    vector<double> t(n), P[3];
    for (auto& p : P) p.resize(n);
    double tm = 0;
    for (int i = 0; i < n; i++) {
        t[i] = i / fps; tm += t[i] / n;
        double Z = f * (BALL_D / 2) / b[i].r;
        P[0][i] = (b[i].cx - px) * Z / f; P[1][i] = (b[i].cy - py) * Z / f; P[2][i] = Z;
    }
    for (int k = 0; k < 3; k++) {   // P = c0 + c1 t + c2 t^2 (tm merkezli)
        double a[3][4] = {};
        for (int i = 0; i < n; i++) {
            double u = t[i] - tm, ph[3] = {1, u, u * u};
            for (int r = 0; r < 3; r++) { for (int c = 0; c < 3; c++) a[r][c] += ph[r] * ph[c]; a[r][3] += ph[r] * P[k][i]; }
        }
        if (!solve3(a)) return 0;
        v[k] = a[1][3];             // u=0 (orta nokta) türevi
    }
    return 1;
}

void sc_decompose(const double w[3], const double v[3], const double up[3], double out[3]) {
    double vu = v[0]*up[0] + v[1]*up[1] + v[2]*up[2];
    double f[3] = {v[0]-vu*up[0], v[1]-vu*up[1], v[2]-vu*up[2]};
    double nf = std::sqrt(f[0]*f[0] + f[1]*f[1] + f[2]*f[2]); for (auto& c : f) c /= nf;
    double s[3] = {up[1]*f[2]-up[2]*f[1], up[2]*f[0]-up[0]*f[2], up[0]*f[1]-up[1]*f[0]};   // up x f
    out[0] = 60 * (w[0]*s[0] + w[1]*s[1] + w[2]*s[2]);
    out[1] = 60 * (w[0]*up[0] + w[1]*up[1] + w[2]*up[2]);
    out[2] = 60 * (w[0]*f[0] + w[1]*f[1] + w[2]*f[2]);
}

// ------------------------------------------------------------ spin
static void rodrigues(const double* r, M3 R) {
    double th = std::sqrt(r[0]*r[0] + r[1]*r[1] + r[2]*r[2]);
    if (th < 1e-12) { double I[9] = {1,0,0,0,1,0,0,0,1}; memcpy(R, I, sizeof I); return; }
    double k[3] = {r[0]/th, r[1]/th, r[2]/th}, c = std::cos(th), s = std::sin(th), C = 1 - c;
    R[0] = c + C*k[0]*k[0];       R[1] = C*k[0]*k[1] - s*k[2]; R[2] = C*k[0]*k[2] + s*k[1];
    R[3] = C*k[1]*k[0] + s*k[2];  R[4] = c + C*k[1]*k[1];      R[5] = C*k[1]*k[2] - s*k[0];
    R[6] = C*k[2]*k[0] - s*k[1];  R[7] = C*k[2]*k[1] + s*k[0]; R[8] = c + C*k[2]*k[2];
}
static vector<float> gauss(const vector<float>& src, int w, int h, double sg) {
    int rad = int(std::ceil(3 * sg)); vector<float> k(2 * rad + 1); double s = 0;
    for (int i = -rad; i <= rad; i++) { k[i + rad] = float(std::exp(-i * i / (2 * sg * sg))); s += k[i + rad]; }
    for (auto& x : k) x /= float(s);
    vector<float> tmp(src.size()), dst(src.size());
    auto cl = [](int v, int n) { return v < 0 ? 0 : (v >= n ? n - 1 : v); };
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { float a = 0; for (int i = -rad; i <= rad; i++) a += k[i + rad] * src[y * w + cl(x + i, w)]; tmp[y * w + x] = a; }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { float a = 0; for (int i = -rad; i <= rad; i++) a += k[i + rad] * tmp[cl(y + i, h) * w + x]; dst[y * w + x] = a; }
    return dst;
}
struct Patch {
    int w, h; double cx, cy, r; vector<float> coarse, fine;
    Patch(const uint8_t* fr, int W, int H, const sc_ball& b) {
        int m = int(b.r) + 6, x0 = int(std::lround(b.cx)) - m, y0 = int(std::lround(b.cy)) - m;
        w = h = 2 * m + 1; vector<float> g(size_t(w) * h);
        double s = 0, s2 = 0; long n = 0;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int X = std::min(std::max(x + x0, 0), W - 1), Y = std::min(std::max(y + y0, 0), H - 1);
            float v = fr[size_t(Y) * W + X]; g[y * w + x] = v;
            double dx = x + x0 - b.cx, dy = y + y0 - b.cy;
            if (dx*dx + dy*dy < 0.81 * b.r * b.r) { s += v; s2 += v * v; n++; }
        }
        double mu = s / n, sd = std::sqrt(std::max(s2 / n - mu * mu, 1e-6));
        for (auto& v : g) v = float((v - mu) / sd);
        cx = b.cx - x0; cy = b.cy - y0; r = b.r;
        coarse = gauss(g, w, h, 1.6); fine = gauss(g, w, h, 0.7);
    }
    float at(const vector<float>& im, double x, double y) const {
        if (x < 0 || y < 0 || x >= w - 1 || y >= h - 1) return 0;
        int xi = int(x), yi = int(y); double fx = x - xi, fy = y - yi;
        const float* p = &im[size_t(yi) * w + xi];
        return float((1 - fy) * ((1 - fx) * p[0] + fx * p[1]) + fy * ((1 - fx) * p[w] + fx * p[w + 1]));
    }
};
struct Pts { vector<double> n; Pts() {   // Fibonacci küre, kameraya bakan nz<-0.35
    int N = 1400; for (int i = 0; i < N; i++) {
        double z = 1 - 2 * (i + 0.5) / N, ph = M_PI * (1 + std::sqrt(5.0)) * (i + 0.5), rr = std::sqrt(1 - z*z);
        if (z < -0.35) { n.push_back(rr * std::cos(ph)); n.push_back(rr * std::sin(ph)); n.push_back(z); } } } };
static const Pts& pts() { static Pts p; return p; }

static double cost(const Patch& A, const Patch& B, const vector<float>& va, const double* rv, bool fine) {
    M3 R; rodrigues(rv, R); const vector<float>& ib = fine ? B.fine : B.coarse;
    const vector<double>& N = pts().n; int M = int(N.size() / 3), cnt = 0; double acc = 0;
    for (int i = 0; i < M; i++) {
        const double* n = &N[3 * i];
        double rz = R[6]*n[0] + R[7]*n[1] + R[8]*n[2]; if (rz >= -0.3) continue;
        double rx = R[0]*n[0] + R[1]*n[1] + R[2]*n[2], ry = R[3]*n[0] + R[4]*n[1] + R[5]*n[2];
        double d = B.at(ib, B.cx + B.r * rx, B.cy + B.r * ry) - va[i]; acc += d * d; cnt++;
    }
    return cnt < 0.30 * M ? 1e9 : acc / cnt;
}
template <class F> static void nelder_mead(F f, double x[3], double step, double& fbest) {
    double s[4][3], v[4]; for (int i = 0; i < 4; i++) { memcpy(s[i], x, 24); if (i) s[i][i - 1] += step; v[i] = f(s[i]); }
    for (int it = 0; it < 200; it++) {
        int o[4] = {0,1,2,3}; std::sort(o, o + 4, [&](int a, int b) { return v[a] < v[b]; });
        double S[4][3], V[4]; for (int i = 0; i < 4; i++) { memcpy(S[i], s[o[i]], 24); V[i] = v[o[i]]; }
        memcpy(s, S, sizeof S); memcpy(v, V, sizeof V);
        double size = 0; for (int i = 1; i < 4; i++) for (int k = 0; k < 3; k++) size = std::max(size, std::fabs(s[i][k] - s[0][k]));
        if (size < 1e-3 && v[3] - v[0] < 1e-5) break;
        double c[3] = {}, xr[3], xe[3], xc[3];
        for (int i = 0; i < 3; i++) for (int k = 0; k < 3; k++) c[k] += s[i][k] / 3;
        for (int k = 0; k < 3; k++) xr[k] = c[k] + (c[k] - s[3][k]);
        double fr = f(xr);
        auto put = [&](double* p, double fv) { memcpy(s[3], p, 24); v[3] = fv; };
        if (fr < v[0]) { for (int k = 0; k < 3; k++) xe[k] = c[k] + 2 * (c[k] - s[3][k]); double fe = f(xe); if (fe < fr) put(xe, fe); else put(xr, fr); }
        else if (fr < v[2]) put(xr, fr);
        else {
            bool out = fr < v[3]; for (int k = 0; k < 3; k++) xc[k] = c[k] + (out ? 0.5 : -0.5) * (out ? (xr[k] - c[k]) : (s[3][k] - c[k]));
            double fc = f(xc);
            if (fc < (out ? fr : v[3])) put(xc, fc);
            else for (int i = 1; i < 4; i++) { for (int k = 0; k < 3; k++) s[i][k] = s[0][k] + 0.5 * (s[i][k] - s[0][k]); v[i] = f(s[i]); }
        }
    }
    int b = 0; for (int i = 1; i < 4; i++) if (v[i] < v[b]) b = i; memcpy(x, s[b], 24); fbest = v[b];
}
int sc_estimate_rotation(const uint8_t* fa, const sc_ball* a, const uint8_t* fb, const sc_ball* b, int w, int h,
                         double max_deg, double rv_out[3], double* cost_out) {
    Patch A(fa, w, h, *a), B(fb, w, h, *b);
    const vector<double>& N = pts().n; int M = int(N.size() / 3);
    vector<float> vc(M), vf(M);
    for (int i = 0; i < M; i++) { vc[i] = A.at(A.coarse, A.cx + A.r * N[3*i], A.cy + A.r * N[3*i+1]); vf[i] = A.at(A.fine, A.cx + A.r * N[3*i], A.cy + A.r * N[3*i+1]); }
    double lim = max_deg * M_PI / 180, step = 0.2; int K = int(lim / step);
    struct C { double c; double rv[3]; }; vector<C> cand;
    for (int i = -K; i <= K; i++) for (int j = -K; j <= K; j++) for (int k = -K; k <= K; k++) {
        double rv[3] = {i * step, j * step, k * step};
        if (std::sqrt(rv[0]*rv[0] + rv[1]*rv[1] + rv[2]*rv[2]) > lim) continue;
        cand.push_back({cost(A, B, vc, rv, false), {rv[0], rv[1], rv[2]}});
    }
    int top = std::min<int>(10, int(cand.size()));
    std::partial_sort(cand.begin(), cand.begin() + top, cand.end(), [](const C& x, const C& y) { return x.c < y.c; });
    double best = 1e18;
    for (int t = 0; t < top; t++) {
        double x[3] = {cand[t].rv[0], cand[t].rv[1], cand[t].rv[2]}, fv;
        nelder_mead([&](const double* p) { return cost(A, B, vf, p, true); }, x, 0.08, fv);
        if (fv < best) { best = fv; memcpy(rv_out, x, 24); }
    }
    if (cost_out) *cost_out = best;
    return best < 1e8;
}

// Tüm kare çiftlerinde ortak (sabit) dönüş: sum_i cost(frame_i -> frame_i+1).
int sc_estimate_spin(const uint8_t* const* frames, const sc_ball* balls, int n, int w, int h,
                     double max_deg, double rv_out[3], double* cost_out) {
    if (n < 2) return 0;
    vector<Patch> P; for (int i = 0; i < n; i++) P.emplace_back(frames[i], w, h, balls[i]);
    const vector<double>& N = pts().n; int M = int(N.size() / 3);
    vector<vector<float>> vc(n, vector<float>(M)), vf(n, vector<float>(M));
    for (int k = 0; k < n; k++) for (int i = 0; i < M; i++) {
        double x = P[k].cx + P[k].r * N[3*i], y = P[k].cy + P[k].r * N[3*i+1];
        vc[k][i] = P[k].at(P[k].coarse, x, y); vf[k][i] = P[k].at(P[k].fine, x, y); }
    auto total = [&](const double* rv, bool fine) { double s = 0;
        for (int k = 0; k + 1 < n; k++) s += cost(P[k], P[k+1], fine ? vf[k] : vc[k], rv, fine);
        return s / (n - 1); };
    double lim = max_deg * M_PI / 180, step = 0.2; int K = int(lim / step);
    struct C { double c; double rv[3]; }; vector<C> cand;
    for (int i = -K; i <= K; i++) for (int j = -K; j <= K; j++) for (int k = -K; k <= K; k++) {
        double rv[3] = {i * step, j * step, k * step};
        if (std::sqrt(rv[0]*rv[0] + rv[1]*rv[1] + rv[2]*rv[2]) > lim) continue;
        cand.push_back({total(rv, false), {rv[0], rv[1], rv[2]}}); }
    int top = std::min<int>(10, int(cand.size()));
    std::partial_sort(cand.begin(), cand.begin() + top, cand.end(), [](const C& x, const C& y) { return x.c < y.c; });
    double best = 1e18;
    for (int t = 0; t < top; t++) {
        double x[3] = {cand[t].rv[0], cand[t].rv[1], cand[t].rv[2]}, fv;
        nelder_mead([&](const double* q) { return total(q, true); }, x, 0.08, fv);
        if (fv < best) { best = fv; memcpy(rv_out, x, 24); } }
    if (cost_out) *cost_out = best;
    return best < 1e8;
}

// ------------------------------------------------------------ masa + düşüş yeri
static const double TABLE_L = 2.74, TABLE_W = 1.525, NET_H = 0.1525, NET_U = 1.37, BALL_R = 0.02;

static void jacobi9(double a[9][9], double w[9], double v[9][9]) {
    for (int i = 0; i < 9; i++) for (int j = 0; j < 9; j++) v[i][j] = (i == j);
    for (int sweep = 0; sweep < 80; sweep++) {
        double off = 0; for (int p = 0; p < 9; p++) for (int q = p + 1; q < 9; q++) off += a[p][q] * a[p][q];
        if (off < 1e-26) break;
        for (int p = 0; p < 9; p++) for (int q = p + 1; q < 9; q++) {
            if (std::fabs(a[p][q]) < 1e-30) continue;
            double th = (a[q][q] - a[p][p]) / (2 * a[p][q]);
            double t = (th >= 0 ? 1.0 : -1.0) / (std::fabs(th) + std::sqrt(th * th + 1));
            double c = 1 / std::sqrt(t * t + 1), s = t * c;
            for (int k = 0; k < 9; k++) { double x = a[k][p], y = a[k][q]; a[k][p] = c * x - s * y; a[k][q] = s * x + c * y; }
            for (int k = 0; k < 9; k++) { double x = a[p][k], y = a[q][k]; a[p][k] = c * x - s * y; a[q][k] = s * x + c * y; }
            for (int k = 0; k < 9; k++) { double x = v[k][p], y = v[k][q]; v[k][p] = c * x - s * y; v[k][q] = s * x + c * y; }
        }
    }
    for (int i = 0; i < 9; i++) w[i] = a[i][i];
}
static void norm_pts(const double* p, int n, double& mx, double& my, double& sc) {
    mx = my = 0; for (int i = 0; i < n; i++) { mx += p[2*i] / n; my += p[2*i+1] / n; }
    double d = 0; for (int i = 0; i < n; i++) d += std::hypot(p[2*i] - mx, p[2*i+1] - my) / n;
    sc = d > 1e-12 ? std::sqrt(2.0) / d : 1;
}
static void cross3(const double* a, const double* b, double* c) { c[0]=a[1]*b[2]-a[2]*b[1]; c[1]=a[2]*b[0]-a[0]*b[2]; c[2]=a[0]*b[1]-a[1]*b[0]; }
static double dot3(const double* a, const double* b) { return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]; }
static void unit3(double* a) { double n = std::sqrt(dot3(a, a)); for (int i = 0; i < 3; i++) a[i] /= n; }


static void matmul3(const double* A, const double* B, double* C) {
    double T[9]; for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) { T[3*i+j] = 0; for (int k = 0; k < 3; k++) T[3*i+j] += A[3*i+k] * B[3*k+j]; }
    memcpy(C, T, sizeof T);
}
static bool solveN(double* A, double* b, int n) {            // A: n x n satır-sıralı, b: n -> çözüm b'de
    for (int i = 0; i < n; i++) {
        int p = i; for (int r = i + 1; r < n; r++) if (std::fabs(A[r*n+i]) > std::fabs(A[p*n+i])) p = r;
        if (std::fabs(A[p*n+i]) < 1e-18) return false;
        for (int c = 0; c < n; c++) std::swap(A[i*n+c], A[p*n+c]); std::swap(b[i], b[p]);
        for (int r = i + 1; r < n; r++) { double k = A[r*n+i] / A[i*n+i]; for (int c = i; c < n; c++) A[r*n+c] -= k * A[i*n+c]; b[r] -= k * b[i]; }
    }
    for (int i = n - 1; i >= 0; i--) { for (int c = i + 1; c < n; c++) b[i] -= A[i*n+c] * b[c]; b[i] /= A[i*n+i]; }
    return true;
}
// R: satır-sıralı 3x3 (sütunlar r1,r2,r3). res: 2n artık (null olabilir). Dönüş: kareler toplamı.
static double reproj_res(const double* R, const double* t, const double* img, const double* tab, int n, double f, double ppx, double ppy, double* res) {
    double acc = 0;
    for (int i = 0; i < n; i++) {
        double X = tab[2*i], Y = tab[2*i+1], P[3];
        for (int k = 0; k < 3; k++) P[k] = R[3*k] * X + R[3*k+1] * Y + t[k];
        double rx = ppx + f * P[0] / P[2] - img[2*i], ry = ppy + f * P[1] / P[2] - img[2*i+1];
        if (res) { res[2*i] = rx; res[2*i+1] = ry; } acc += rx*rx + ry*ry;
    }
    return acc;
}
static void refine_pose(const double* img, const double* tab, int n, double f, double ppx, double ppy, double R[9], double t[3]) {
    double lam = 1e-3, cost = reproj_res(R, t, img, tab, n, f, ppx, ppy, nullptr);
    for (int it = 0; it < 60; it++) {
        vector<double> r(2 * n), J(size_t(2 * n) * 6); reproj_res(R, t, img, tab, n, f, ppx, ppy, r.data());
        const double eps = 1e-6;
        for (int k = 0; k < 6; k++) {
            double Rk[9], tk[3]; memcpy(Rk, R, sizeof Rk); memcpy(tk, t, sizeof tk);
            if (k < 3) { double d[3] = {0, 0, 0}; d[k] = eps; M3 dR; rodrigues(d, dR); matmul3(dR, R, Rk); } else tk[k - 3] += eps;
            vector<double> r2(2 * n); reproj_res(Rk, tk, img, tab, n, f, ppx, ppy, r2.data());
            for (int i = 0; i < 2 * n; i++) J[size_t(i) * 6 + k] = (r2[i] - r[i]) / eps;
        }
        double JTJ[36] = {}, JTr[6] = {};
        for (int i = 0; i < 2 * n; i++) for (int a = 0; a < 6; a++) { JTr[a] += J[i*6+a] * r[i]; for (int b = 0; b < 6; b++) JTJ[a*6+b] += J[i*6+a] * J[i*6+b]; }
        bool improved = false;
        for (int tries = 0; tries < 8 && !improved; tries++) {
            double A[36], d[6]; memcpy(A, JTJ, sizeof A); for (int a = 0; a < 6; a++) { A[a*7] += lam * (JTJ[a*7] + 1e-12); d[a] = -JTr[a]; }
            if (!solveN(A, d, 6)) { lam *= 10; continue; }
            double Rn[9], tn[3] = {t[0] + d[3], t[1] + d[4], t[2] + d[5]}; M3 dR; rodrigues(d, dR); matmul3(dR, R, Rn);
            double c2 = reproj_res(Rn, tn, img, tab, n, f, ppx, ppy, nullptr);
            if (c2 < cost && tn[2] > 0) { memcpy(R, Rn, sizeof Rn); memcpy(t, tn, sizeof tn); cost = c2; lam *= 0.3; improved = true;
                if (std::sqrt(d[0]*d[0] + d[1]*d[1] + d[2]*d[2] + d[3]*d[3] + d[4]*d[4] + d[5]*d[5]) < 1e-9) return; }
            else lam *= 10;
        }
        if (!improved) break;
    }
}

int sc_table_from_points(const double* img, const double* tab, int n, double f, double ppx, double ppy,
                         sc_table* out, double* rms_px) {
    if (n < 4) return 0;
    double mxi, myi, si, mxt, myt, st; norm_pts(img, n, mxi, myi, si); norm_pts(tab, n, mxt, myt, st);
    double A[9][9] = {};
    for (int i = 0; i < n; i++) {
        double x = (img[2*i] - mxi) * si, y = (img[2*i+1] - myi) * si, X = (tab[2*i] - mxt) * st, Y = (tab[2*i+1] - myt) * st;
        double r1[9] = {-X, -Y, -1, 0, 0, 0, x * X, x * Y, x}, r2[9] = {0, 0, 0, -X, -Y, -1, y * X, y * Y, y};
        for (int a = 0; a < 9; a++) for (int b = 0; b < 9; b++) A[a][b] += r1[a] * r1[b] + r2[a] * r2[b];
    }
    double w[9], V[9][9]; jacobi9(A, w, V);
    int mi = 0; for (int i = 1; i < 9; i++) if (w[i] < w[mi]) mi = i;
    double Hn[9]; for (int i = 0; i < 9; i++) Hn[i] = V[i][mi];
    // H = Ti^-1 * Hn * Tt
    double Ti_inv[9] = {1/si, 0, mxi, 0, 1/si, myi, 0, 0, 1}, Tt[9] = {st, 0, -st*mxt, 0, st, -st*myt, 0, 0, 1}, T1[9], H[9];
    for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) { T1[3*i+j] = 0; for (int k = 0; k < 3; k++) T1[3*i+j] += Ti_inv[3*i+k] * Hn[3*k+j]; }
    for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) { H[3*i+j] = 0; for (int k = 0; k < 3; k++) H[3*i+j] += T1[3*i+k] * Tt[3*k+j]; }
    // M = K^-1 H
    double M[9]; for (int j = 0; j < 3; j++) { M[j] = (H[j] - ppx * H[6+j]) / f; M[3+j] = (H[3+j] - ppy * H[6+j]) / f; M[6+j] = H[6+j]; }
    double h1[3] = {M[0], M[3], M[6]}, h2[3] = {M[1], M[4], M[7]}, h3[3] = {M[2], M[5], M[8]};
    double lam = 2.0 / (std::sqrt(dot3(h1, h1)) + std::sqrt(dot3(h2, h2)));
    double r1[3], r2[3], t[3]; for (int i = 0; i < 3; i++) { r1[i] = lam * h1[i]; r2[i] = lam * h2[i]; t[i] = lam * h3[i]; }
    if (t[2] < 0) for (int i = 0; i < 3; i++) { r1[i] = -r1[i]; r2[i] = -r2[i]; t[i] = -t[i]; }
    unit3(r1); double d = dot3(r2, r1); for (int i = 0; i < 3; i++) r2[i] -= d * r1[i]; unit3(r2);
    double r3[3]; cross3(r1, r2, r3);
    for (int i = 0; i < 3; i++) { out->R[3*i] = r1[i]; out->R[3*i+1] = r2[i]; out->R[3*i+2] = r3[i]; out->t[i] = t[i]; }
    refine_pose(img, tab, n, f, ppx, ppy, out->R, out->t);       // Levenberg-Marquardt: yeniden izdüşüm hatasını azalt
    for (int i = 0; i < 3; i++) { r1[i] = out->R[3*i]; r2[i] = out->R[3*i+1]; r3[i] = out->R[3*i+2]; t[i] = out->t[i]; }
    out->s = dot3(r3, t) > 0 ? -1.0 : 1.0;          // kamera masa düzleminin üstünde varsayılır
    if (rms_px) {
        double acc = 0;
        for (int i = 0; i < n; i++) {
            double P[3]; for (int k = 0; k < 3; k++) P[k] = r1[k] * tab[2*i] + r2[k] * tab[2*i+1] + t[k];
            double px = ppx + f * P[0] / P[2], py = ppy + f * P[1] / P[2];
            acc += (px - img[2*i]) * (px - img[2*i]) + (py - img[2*i+1]) * (py - img[2*i+1]);
        }
        *rms_px = std::sqrt(acc / n);
    }
    return 1;
}
void sc_to_table(const sc_table* T, const double P[3], double o[3]) {
    double d[3] = {P[0] - T->t[0], P[1] - T->t[1], P[2] - T->t[2]};
    o[0] = T->R[0]*d[0] + T->R[3]*d[1] + T->R[6]*d[2];
    o[1] = T->R[1]*d[0] + T->R[4]*d[1] + T->R[7]*d[2];
    o[2] = T->s * (T->R[2]*d[0] + T->R[5]*d[1] + T->R[8]*d[2]);
}
static bool line_fit(const vector<double>& t, const vector<double>& y, int i0, int i1, double& a, double& b) { // y = a + b t, [i0,i1]
    int n = i1 - i0 + 1; if (n < 2) return false; double st = 0, sy = 0, stt = 0, sty = 0;
    for (int i = i0; i <= i1; i++) { st += t[i]; sy += y[i]; stt += t[i]*t[i]; sty += t[i]*y[i]; }
    double den = n * stt - st * st; if (std::fabs(den) < 1e-18) return false;
    b = (n * sty - st * sy) / den; a = (sy - b * st) / n; return true;
}
int sc_placement_analyze(const sc_table* T, const sc_ball* b, int n, double fps, double f, double ppx, double ppy, sc_placement* o) {
    memset(o, 0, sizeof *o); if (n < 5) return 0;
    vector<double> t(n), u(n), v(n), h(n);
    for (int i = 0; i < n; i++) {
        double Z = f * (BALL_D / 2) / b[i].r, P[3] = {(b[i].cx - ppx) * Z / f, (b[i].cy - ppy) * Z / f, Z}, q[3];
        sc_to_table(T, P, q); t[i] = i / fps; u[i] = q[0]; v[i] = q[1]; h[i] = q[2]; o->max_h = std::max(o->max_h, h[i]);
    }
    // ağ geçişi
    for (int i = 1; i < n; i++) if ((u[i-1] - NET_U) * (u[i] - NET_U) <= 0 && u[i] != u[i-1]) {
        double k = (NET_U - u[i-1]) / (u[i] - u[i-1]); o->crossed_net = 1; o->net_clear = h[i-1] + k * (h[i] - h[i-1]) - NET_H; break; }
    // masa sekmesi: sekme öncesi/sonrası yükseklikleri yerçekimli parabola (h + g t²/2 = a + b t) ile uydur;
    // sekme anı = öncesi parabolun h=R'ye (top merkezi masa üstünde yarıçap kadar) ulaştığı an.
    const double g = 9.81; const int W = 10;
    int k = int(std::min_element(h.begin(), h.end()) - h.begin());
    double tb = t[k], a1 = 0, b1 = 0, a2 = 0, b2 = 0, au1, bu1, au2, bu2, av1, bv1, av2, bv2;
    vector<double> hc(n); for (int i = 0; i < n; i++) hc[i] = h[i] + 0.5 * g * t[i] * t[i];
    int p0 = 0, p1 = -1, q0 = 0, q1 = -1;
    for (int it = 0; it < 3; it++) {
        p1 = -1; q0 = n;
        for (int i = 0; i < n; i++) { if (t[i] < tb - 0.3 / fps) p1 = i; if (t[i] > tb + 0.3 / fps && q0 == n) q0 = i; }
        p0 = std::max(0, p1 - W + 1); q1 = std::min(n - 1, q0 + W - 1);
        if (p1 - p0 + 1 < 3 || q1 - q0 + 1 < 3) return 1;
        if (!line_fit(t, hc, p0, p1, a1, b1) || !line_fit(t, hc, q0, q1, a2, b2)) return 1;
        double disc = b1 * b1 - 2 * g * (BALL_R - a1);
        if (disc < 0) return 1;                    // top masaya inmiyor (veya inen dal yok)
        tb = (b1 + std::sqrt(disc)) / g;
    }
    double h_post = a2 + b2 * tb - 0.5 * g * tb * tb;
    if (std::fabs(h_post - BALL_R) > 0.04 || tb < t[std::max(0, k - 2)] - 1e-9 || tb > t[std::min(n - 1, k + 2)] + 1e-9) return 1;
    if (!(line_fit(t, u, p0, p1, au1, bu1) && line_fit(t, u, q0, q1, au2, bu2) && line_fit(t, v, p0, p1, av1, bv1) && line_fit(t, v, q0, q1, av2, bv2))) return 1;
    o->bounced = 1; o->t_bounce = tb; o->u = 0.5 * (au1 + bu1 * tb + au2 + bu2 * tb); o->v = 0.5 * (av1 + bv1 * tb + av2 + bv2 * tb);
    o->in_table = o->u >= 0 && o->u <= TABLE_L && o->v >= 0 && o->v <= TABLE_W;
    return 1;
}

// ------------------------------------------------------------ top kalibrasyonu / sağlam tespit
int sc_detect_ex(const uint8_t* f, const uint8_t* bg, int w, int h, int thr, double rmin, double rmax, double r_ref,
                 sc_ball* out) {
    if (w < 3 || h < 3 || rmin <= 0 || rmax < rmin) return 0;
    const size_t N = size_t(w) * h;
    vector<uint8_t> m(N, 0), dil(N, 0);
    for (size_t i = 0; i < N; i++) m[i] = std::abs(int(f[i]) - int(bg[i])) > thr;
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {
        size_t i = size_t(y) * w + x;
        if (m[i]) for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) dil[i + dy * w + dx] = 1;
    }
    struct Comp { long n; int x0, y0, x1, y1; };
    vector<Comp> comps(1, Comp{0, 0, 0, -1, -1});
    vector<int> lab(N, 0), st;
    for (size_t s = 0; s < N; s++) {
        if (!dil[s] || lab[s]) continue;
        const int L = int(comps.size());
        Comp c{0, w, h, -1, -1};
        st.assign(1, int(s)); lab[s] = L;
        while (!st.empty()) {
            int i = st.back(); st.pop_back();
            int x = i % w, y = i / w;
            if (m[i]) { c.n++; c.x0 = std::min(c.x0, x); c.x1 = std::max(c.x1, x); c.y0 = std::min(c.y0, y); c.y1 = std::max(c.y1, y); }
            for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                int xx = x + dx, yy = y + dy; if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
                int j = yy * w + xx; if (dil[j] && !lab[j]) { lab[j] = L; st.push_back(j); }
            }
        }
        comps.push_back(c);
    }
    int best = -1; double bestScore = 1e300; sc_ball bestBall{0, 0, 0};
    for (int L = 1; L < int(comps.size()); L++) {
        const Comp& c = comps[L];
        if (c.n < 20 || c.x1 < c.x0) continue;
        const int bw = c.x1 - c.x0 + 1, bh = c.y1 - c.y0 + 1;
        const double rb = 0.25 * (bw + bh);
        if (rb < 0.6 * rmin || rb > 1.6 * rmax) continue;
        if (double(std::max(bw, bh)) / std::min(bw, bh) > 2.2) continue;       // uzun leke (kol, raket sapı, hareket izi)
        double A = 0, sx = 0, sy = 0;                                           // satır aralıklarıyla doldurulmuş alan
        for (int y = c.y0; y <= c.y1; y++) {
            int x0 = -1, x1 = -1;
            for (int x = c.x0; x <= c.x1; x++) { size_t i = size_t(y) * w + x; if (m[i] && lab[i] == L) { if (x0 < 0) x0 = x; x1 = x; } }
            if (x0 < 0) continue;
            double n = x1 - x0 + 1; A += n; sy += n * y; sx += n * (x0 + x1) / 2.0;
        }
        if (A <= 0) continue;
        const double r = std::sqrt(A / M_PI);
        if (r < rmin || r > rmax) continue;
        const double fill = A / (M_PI / 4.0 * bw * bh);                        // disk ≈ 1, dikdörtgen ≈ 1.27, ince çapraz şerit << 1
        if (fill < 0.6 || fill > 1.15) continue;
        const double score = r_ref > 0 ? std::fabs(std::log(r / r_ref)) : -A;
        if (score < bestScore) { bestScore = score; best = L; bestBall = sc_ball{sx / A + 0.5, sy / A + 0.5, r}; }
    }
    if (best < 0) return 0;
    *out = bestBall;
    return 1;
}

int sc_ball_expected_r(const sc_table* T, double f, double ppx, double ppy, double cx, double cy, double* r_exp) {
    const double d[3] = {(cx - ppx) / f, (cy - ppy) / f, 1.0};
    const double n[3] = {T->R[2], T->R[5], T->R[8]};
    const double nd = dot3(n, d), nt = dot3(n, T->t);
    if (std::fabs(nd) < 1e-9) return 0;
    // s * (n · (λ d - t)) = BALL_R  ->  λ = (s * BALL_R + n · t) / (n · d)   (s = ±1)
    const double lam = (T->s * BALL_R + nt) / nd;
    if (!(lam > 0.05)) return 0;                    // kameranın arkası ya da kameraya 5 cm'den yakın: geçersiz
    *r_exp = f * BALL_R / lam;                      // d_z = 1 olduğundan Z = λ; sc_velocity ile aynı model
    return 1;
}

int sc_ball_stats(const uint8_t* f, int w, int h, const sc_ball* b, double* p10, double* p90, double* sat) {
    const double rr = 0.8 * b->r;
    if (rr < 2) return 0;
    long hist[256] = {0}, cnt = 0, nsat = 0;
    const int y0 = std::max(0, int(b->cy - rr)), y1 = std::min(h - 1, int(b->cy + rr));
    const int x0 = std::max(0, int(b->cx - rr)), x1 = std::min(w - 1, int(b->cx + rr));
    for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
        const double dx = x + 0.5 - b->cx, dy = y + 0.5 - b->cy;
        if (dx * dx + dy * dy > rr * rr) continue;
        const uint8_t v = f[size_t(y) * w + x]; hist[v]++; cnt++; if (v >= 250) nsat++;
    }
    if (cnt < 10) return 0;
    long acc = 0; int a = -1, c = -1;
    for (int v = 0; v < 256; v++) { acc += hist[v]; if (a < 0 && acc >= cnt / 10) a = v; if (c < 0 && acc >= cnt * 9 / 10) { c = v; break; } }
    *p10 = a; *p90 = c; *sat = double(nsat) / cnt;
    return 1;
}

void sc_table_up(const sc_table* T, double up[3]) {
    for (int i = 0; i < 3; i++) up[i] = T->s * T->R[3 * i + 2];
    unit3(up);
}

// ------------------------------------------------------------ çizgi + nokta ile masa pozu (bilinen odak)
namespace {
struct TC {
    const double *pi, *pt; int n; const double* li; const int* lk; const double* lc; int m; double f, px, py;
};
template <int N> void jacobiN(double a[N][N], double w[N]) {
    for (int sweep = 0; sweep < 100; sweep++) {
        double off = 0; for (int p = 0; p < N; p++) for (int q = p + 1; q < N; q++) off += a[p][q] * a[p][q];
        if (off < 1e-30) break;
        for (int p = 0; p < N; p++) for (int q = p + 1; q < N; q++) {
            if (std::fabs(a[p][q]) < 1e-300) continue;
            double th = (a[q][q] - a[p][p]) / (2 * a[p][q]);
            double t = (th >= 0 ? 1.0 : -1.0) / (std::fabs(th) + std::sqrt(th * th + 1));
            double c = 1 / std::sqrt(t * t + 1), s = t * c;
            for (int k = 0; k < N; k++) { double x = a[k][p], y = a[k][q]; a[k][p] = c * x - s * y; a[k][q] = s * x + c * y; }
            for (int k = 0; k < N; k++) { double x = a[p][k], y = a[q][k]; a[p][k] = c * x - s * y; a[q][k] = s * x + c * y; }
        }
    }
    for (int i = 0; i < N; i++) w[i] = a[i][i];
}
// R satır-sıralı (kamera <- masa), t öteleme. res: n*2 + m artık (px).
int tc_res(const TC& c, const double* R, const double* t, double* res) {
    int k = 0;
    for (int i = 0; i < c.n; i++) {
        const double u = c.pt[2*i], v = c.pt[2*i+1];
        double P[3]; for (int r = 0; r < 3; r++) P[r] = R[3*r] * u + R[3*r+1] * v + t[r];
        if (P[2] < 1e-3) { res[k++] = 1e3; res[k++] = 1e3; continue; }
        res[k++] = c.px + c.f * P[0] / P[2] - c.pi[2*i];
        res[k++] = c.py + c.f * P[1] / P[2] - c.pi[2*i+1];
    }
    for (int j = 0; j < c.m; j++) {
        double a[2][2];
        if (c.lk[j] == 0) { a[0][0] = c.lc[j]; a[0][1] = 0; a[1][0] = c.lc[j]; a[1][1] = TABLE_W; }
        else { a[0][0] = 0; a[0][1] = c.lc[j]; a[1][0] = TABLE_L; a[1][1] = c.lc[j]; }
        double q[2][3];
        for (int e = 0; e < 2; e++) {
            double P[3]; for (int r = 0; r < 3; r++) P[r] = R[3*r] * a[e][0] + R[3*r+1] * a[e][1] + t[r];
            q[e][0] = c.f * P[0] + c.px * P[2]; q[e][1] = c.f * P[1] + c.py * P[2]; q[e][2] = P[2];
        }
        double l[3]; cross3(q[0], q[1], l);
        const double nn = std::sqrt(l[0] * l[0] + l[1] * l[1]);
        res[k++] = nn < 1e-12 ? 1e3 : (l[0] * c.li[2*j] + l[1] * c.li[2*j+1] + l[2]) / nn;
    }
    return k;
}
double tc_cost(const TC& c, const double* R, const double* t, vector<double>& res) {
    tc_res(c, R, t, res.data()); double s = 0; for (double r : res) s += r * r; return s;
}
void tc_apply(const double* R, const double* t, const double* d, double* Rn, double* tn) {
    M3 dR; rodrigues(d, dR); matmul3(dR, R, Rn); for (int i = 0; i < 3; i++) tn[i] = t[i] + d[3+i];
}
double tc_lm(const TC& c, double R[9], double t[3], int iters, double JtJ_out[6][6]) {
    const int K = 2 * c.n + c.m; vector<double> r0(K), r1(K); vector<double> J(size_t(K) * 6);
    double cost = tc_cost(c, R, t, r0), lam = 1e-3;
    for (int it = 0; it < iters; it++) {
        for (int p = 0; p < 6; p++) {
            double d[6] = {0, 0, 0, 0, 0, 0}; d[p] = 1e-6; double Rn[9], tn[3]; tc_apply(R, t, d, Rn, tn);
            tc_res(c, Rn, tn, r1.data()); for (int k = 0; k < K; k++) J[size_t(k) * 6 + p] = (r1[k] - r0[k]) / 1e-6;
        }
        double A[36] = {}, g[6] = {};
        for (int k = 0; k < K; k++) for (int a = 0; a < 6; a++) { g[a] += J[size_t(k)*6+a] * r0[k]; for (int b = 0; b < 6; b++) A[a*6+b] += J[size_t(k)*6+a] * J[size_t(k)*6+b]; }
        if (JtJ_out) for (int a = 0; a < 6; a++) for (int b = 0; b < 6; b++) JtJ_out[a][b] = A[a*6+b];
        bool improved = false;
        for (int tries = 0; tries < 8; tries++) {
            double B[36]; memcpy(B, A, sizeof B); double d[6]; for (int a = 0; a < 6; a++) { B[a*6+a] *= (1 + lam); B[a*6+a] += 1e-12; d[a] = -g[a]; }
            if (!solveN(B, d, 6)) { lam *= 10; continue; }
            double Rn[9], tn[3]; tc_apply(R, t, d, Rn, tn);
            double c2 = tc_cost(c, Rn, tn, r1);
            if (c2 < cost) { memcpy(R, Rn, sizeof Rn); memcpy(t, tn, sizeof tn); r0.swap(r1); cost = c2; lam = std::max(lam * 0.3, 1e-9); improved = true; break; }
            lam *= 10;
        }
        if (!improved) break;
    }
    return cost;
}
void look_at_pose(const double C[3], const double T[3], double R[9], double t[3]) {
    double f[3] = {T[0] - C[0], T[1] - C[1], T[2] - C[2]}; unit3(f);
    const double z[3] = {0, 0, 1}; double x[3], y[3]; cross3(f, z, x); unit3(x); cross3(f, x, y);
    for (int j = 0; j < 3; j++) { R[j] = x[j]; R[3+j] = y[j]; R[6+j] = f[j]; }
    for (int i = 0; i < 3; i++) t[i] = -(R[3*i] * C[0] + R[3*i+1] * C[1] + R[3*i+2] * C[2]);
}
}  // namespace

int sc_table_solve(const double* pi, const double* pt, int n, const double* li, const int* lk, const double* lc, int m,
                   double f, double ppx, double ppy, int half, sc_table* out, double* rms_px, double cam[4]) {
    if (n < 0 || m < 0 || 2 * n + m < 7) return 0;                  // 6 bilinmeyen + en az 1 fazlalık (hata görülebilsin)
    TC c{pi, pt, n, li, lk, lc, m, f, ppx, ppy};
    const int K = 2 * n + m;
    double bestR[9], bestT[3], bestCost = 1e300;
    const double sgn = half == 0 ? 1.0 : -1.0;                        // rakip yarısı: u ekseninde ayna başlangıçlar
    const double us[2] = {0.0, 0.25}, vs[2] = {-0.15, -0.35}, hs[3] = {0.12, 0.3, 0.55};
    const double tg[3][2] = {{0.55, 0.76}, {0.9, 0.45}, {0.35, 1.1}};
    for (double du : us) for (double cv : vs) for (double ch : hs) for (auto& g : tg) {
        const double C[3] = {NET_U + sgn * du, cv, ch}, T[3] = {half == 0 ? g[0] : TABLE_L - g[0], g[1], 0};
        double R[9], t[3]; look_at_pose(C, T, R, t);
        const double cost = tc_lm(c, R, t, 60, nullptr);
        if (cost < bestCost) { bestCost = cost; memcpy(bestR, R, sizeof R); memcpy(bestT, t, sizeof t); }
    }
    double JtJ[6][6]; bestCost = tc_lm(c, bestR, bestT, 100, JtJ);
    const double rms = std::sqrt(bestCost / K);
    if (rms_px) *rms_px = rms;
    // kamera konumu (masa koordinatı): C = -R^T t
    double C[3]; for (int j = 0; j < 3; j++) C[j] = -(bestR[j] * bestT[0] + bestR[3+j] * bestT[1] + bestR[6+j] * bestT[2]);
    if (cam) { for (int j = 0; j < 3; j++) cam[j] = C[j]; cam[3] = 0; }
    for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) out->R[3*i+j] = bestR[3*i+j];
    for (int i = 0; i < 3; i++) out->t[i] = bestT[i];
    out->s = 1.0;                                                     // R'nin 3. sütunu zaten masadan yukarı
    if (rms > 4.0) return -1;
    double w[6]; { double A[6][6]; memcpy(A, JtJ, sizeof A); jacobiN<6>(A, w); }
    double lo = w[0], hi = w[0]; for (double x : w) { lo = std::min(lo, x); hi = std::max(hi, x); }
    if (!(hi > 0) || lo / hi < 1e-12) return -2;
    // Belirsizlik: dokunuşlarda ~2 px oynama varsayımıyla kamera konumunun standart sapması (Σ = σ² (JᵀJ)⁻¹).
    {
        const double sig = 2.0; double Cov[6][6];
        for (int col = 0; col < 6; col++) {
            double A[36], e[6] = {0, 0, 0, 0, 0, 0}; e[col] = 1;
            for (int i = 0; i < 6; i++) for (int j = 0; j < 6; j++) A[i*6+j] = JtJ[i][j];
            if (!solveN(A, e, 6)) return -2;
            for (int i = 0; i < 6; i++) Cov[i][col] = sig * sig * e[i];
        }
        double Jc[3][6];
        for (int p = 0; p < 6; p++) {
            double d[6] = {0, 0, 0, 0, 0, 0}; d[p] = 1e-6; double Rn[9], tn[3]; tc_apply(bestR, bestT, d, Rn, tn);
            for (int j = 0; j < 3; j++) Jc[j][p] = (-(Rn[j] * tn[0] + Rn[3+j] * tn[1] + Rn[6+j] * tn[2]) - C[j]) / 1e-6;
        }
        double var = 0;
        for (int j = 0; j < 3; j++) for (int a = 0; a < 6; a++) for (int b = 0; b < 6; b++) var += Jc[j][a] * Cov[a][b] * Jc[j][b];
        if (cam) cam[3] = std::sqrt(std::max(var, 0.0));
        if (std::sqrt(std::max(var, 0.0)) > 0.03) return -2;          // 3 cm'den belirsiz: daha çok/çeşitli dokunuş gerek
    }
    const double fwd_u = bestR[6];                                    // kameranın baktığı yönün u bileşeni
    if (C[2] < 0.03 || C[2] > 2.0 || C[1] > 0.25 || C[1] < -2.0 || std::fabs(C[0] - NET_U) > 1.0 ||
        (half == 0 ? fwd_u > 0.15 : fwd_u < -0.15)) return -3;
    return 1;
}

int sc_project(const sc_table* T, double f, double ppx, double ppy, const double q[3], double xy[2]) {
    const double h = T->s * q[2];
    double P[3]; for (int r = 0; r < 3; r++) P[r] = T->R[3*r] * q[0] + T->R[3*r+1] * q[1] + T->R[3*r+2] * h + T->t[r];
    if (P[2] < 1e-3) return 0;
    xy[0] = ppx + f * P[0] / P[2]; xy[1] = ppy + f * P[1] / P[2];
    return 1;
}
