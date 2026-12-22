#import "XRXDropSim.h"
#import <Foundation/Foundation.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

static double XRXRand(XRXSim *s) {   // xorshift64*
    s->rng ^= s->rng >> 12; s->rng ^= s->rng << 25; s->rng ^= s->rng >> 27;
    return (double)((s->rng * 2685821657736338717ULL) >> 11) / 9007199254740992.0;
}
static double XRXBetween(XRXSim *s, double a, double b) { return a + (b - a) * XRXRand(s); }

void XRXSimReset(XRXSim *s, XRXSimOptions o, double width, double height, uint64_t seed) {
    memset(s, 0, sizeof *s);
    s->o = o;
    s->width = width;
    s->height = height;
    s->rng = seed * 0x9E3779B97F4A7C15ULL + 1;
    s->nextID = 1;
    double lo = o.minR * 0.8;
    for (int i = 0; i < o.count && s->n < kXRXSimMax; i++) {
        XRXSimDrop d = { .x = XRXBetween(s, 0, width), .y = XRXBetween(s, 0, height), .r = lo + (o.maxR - lo) * pow(XRXRand(s), 1.5), .id = s->nextID++, .isNew = true };
        s->drops[s->n++] = d;
    }
}

XRXSimOptions XRXSimTier(int tier) {
    static const XRXSimOptions tiers[3] = {
        { .count = 28, .minR = 10, .maxR = 30, .fall = 1.9, .rain = 0.06, .slides = 0.22, .drips = 0.05, .speed = 0.4, .duration = 2700 },
        { .count = 30, .minR = 10, .maxR = 30, .fall = 1.4, .rain = 0.10, .slides = 0.40, .drips = 0.08, .speed = 0.4, .duration = 5400 },
        { .count = 36, .minR = 10, .maxR = 30, .fall = 1.2, .rain = 0.14, .slides = 0.60, .drips = 0.12, .speed = 0.4, .duration = 3600 },
    };
    return tiers[tier < 1 ? 0 : tier > 3 ? 2 : tier - 1];
}

void XRXSimRainOut(XRXSim *s, double seconds, void (^cleared)(double, double, double)) {
    s->raining = true;
    for (int i = 0; i < seconds * 60; i++) XRXSimStep(s, cleared);
    s->raining = false;
    s->time = 0;
    for (int i = 0; i < s->n; i++) {   // 正在冲的收成慢慢溜完最后一小段
        XRXSimDrop *d = &s->drops[i];
        if (d->momentum > 0) { d->run = XRXBetween(s, 20, 80); d->pace = XRXBetween(s, 20, 45); }
        d->momentum = d->momentumX = d->shrink = 0;
    }
}

// 雨停后开始溜一段。越大的越快、溜得越远
static void XRXSlide(XRXSim *s, XRXSimDrop *d) {
    double big = fmax(0, fmin(1, (d->r - s->o.minR) / (s->o.maxR - s->o.minR)));
    d->run = XRXBetween(s, 40, 120) + big * XRXBetween(s, 0, 160);
    d->pace = XRXBetween(s, 16, 30) + big * XRXBetween(s, 5, 35);
    d->rest = 0;
}

double XRXSimDryness(const XRXSim *s) { return s->o.duration > 0 ? fmin(1, s->time / s->o.duration) : 0; }

static int XRXByPlace(const void *a, const void *b) {
    const XRXSimDrop *p = a, *q = b;
    return p->y < q->y ? -1 : p->y > q->y ? 1 : p->x < q->x ? -1 : p->x > q->x ? 1 : 0;
}

bool XRXSimStep(XRXSim *s, void (^cleared)(double, double, double)) {
    const XRXSimOptions *o = &s->o;
    const double ts = o->speed, delta = o->maxR - o->minR, dt = 1.0 / 60;
    XRXSimDrop fresh[8 + kXRXSimMax];   // 这一步新添的（落珠、尾珠），下一步才参与
    int added = 0;
    bool active = false;
    s->time += dt;
    // 雨后还零星添珠、零星往下溜：越往后越稀，到时长的 2/3 停
    double left = o->duration > 0 ? fmax(0, 1 - s->time / (o->duration * 2 / 3)) : 1;
    if (!s->raining && XRXRand(s) < o->drips * left * left * dt && s->n < kXRXSimMax) {
        fresh[added++] = (XRXSimDrop){ .x = XRXBetween(s, 0, s->width), .y = XRXBetween(s, 0, 0.9) * s->height, .r = o->minR + delta * pow(XRXRand(s), 2),
            .spreadX = 0.8, .spreadY = 0.8, .id = s->nextID++, .isNew = true };
        active = true;
    }
    if (!s->raining && XRXRand(s) < o->slides * left * dt) {   // 挑一颗够重的：半径越大越容易被挑中
        double total = 0, top = 0;
        for (int i = 0; i < s->n; i++) if (s->drops[i].run <= 0) top = fmax(top, s->drops[i].r);
        double floor = fmin(o->minR * 1.3, top * 0.6);   // 晚些时候大珠干小了，就轮到剩下里最大的
        for (int i = 0; i < s->n; i++) if (s->drops[i].r > floor && s->drops[i].run <= 0) total += pow(s->drops[i].r - floor, 1.5);
        double pick = XRXRand(s) * total;
        for (int i = 0; i < s->n && total > 0; i++) {
            XRXSimDrop *d = &s->drops[i];
            if (d->r <= floor || d->run > 0) continue;
            pick -= pow(d->r - floor, 1.5);
            if (pick <= 0) { XRXSlide(s, d); break; }
        }
    }
    if (s->raining && XRXRand(s) < o->rain * ts && s->n < kXRXSimMax) {
        double r = o->minR + delta * pow(XRXRand(s), 3);
        fresh[added++] = (XRXSimDrop){ .x = XRXBetween(s, 0, s->width), .y = XRXBetween(s, -0.1, 0.95) * s->height, .r = r,
            .momentum = 1 + (r - o->minR) * 0.1 + XRXBetween(s, 0, 2), .spreadX = 1.5, .spreadY = 1.5, .id = s->nextID++, .isNew = true };
        active = true;
    }
    qsort(s->drops, s->n, sizeof(XRXSimDrop), XRXByPlace);
    for (int i = 0; i < s->n; i++) {
        XRXSimDrop *d = &s->drops[i];
        if (d->killed) continue;
        if (s->raining) {
            if (XRXRand(s) < (d->r - o->minR * o->fall) * (0.1 / delta) * ts) d->momentum += XRXBetween(s, 0, d->r / o->maxR * 4);
            if (d->r <= o->minR && XRXRand(s) < 0.05 * ts) d->shrink += 0.01;
            d->r -= d->shrink * ts;
        } else {
            if (d->rest > 0 && (d->rest -= dt) <= 0) XRXSlide(s, d);
            // 起步慢慢加速，快到头时慢慢停；速度折算成 momentum（每步走 momentum × speed），后面和雨里走同一套
            double want = d->run > 0 ? fmin(d->pace, d->run * 1.8 + 3) : 0;
            double v = d->momentum * ts * 60;
            v += (want - v) * dt / 0.35;
            if (d->run > 0) {
                d->run -= v * dt;
                d->momentumX += XRXBetween(s, -0.012, 0.012);   // 微微左右偏，不走直线
                if (d->run <= 0 && d->r > o->minR * 1.4 && XRXRand(s) < 0.4 * left) d->rest = XRXBetween(s, 0.8, 3.5);   // 歇一下再溜
            } else if (v < 1) v = 0;
            d->momentum = v / (ts * 60);
            double g = d->grow * fmin(1, dt / 0.25);   // 吃进来的水慢慢鼓起来，不一下变大
            d->r = fmin(o->maxR, d->r + g);
            d->grow -= g;
        }
        if (o->duration > 0) d->r -= o->maxR / o->duration * dt * XRXBetween(s, 0.7, 1.3) * (s->raining ? 1 : 0.6);   // 大多数珠子没有 maxR 那么大，照满速干会提早干光
        if (!s->raining && d->r < o->minR * 0.8) d->r -= o->minR / 900 * dt;   // 小尾珠干得快些，给后来的让地方
        if (d->r <= 0) { d->killed = true; continue; }
        if (s->raining || d->momentum > 0) {   // 尾珠
            d->lastSpawn += d->momentum * ts;
            if (d->lastSpawn > d->nextSpawn && s->n + added < kXRXSimMax) {
                fresh[added++] = (XRXSimDrop){ .x = d->x + XRXBetween(s, -d->r, d->r) * 0.1, .y = d->y - d->r * 0.01, .r = d->r * XRXBetween(s, 0.2, 0.45),
                    .spreadY = d->momentum * 0.1, .parent = d->id, .id = s->nextID++, .isNew = true };
                d->r *= pow(0.97, ts);
                d->lastSpawn = 0;
                d->nextSpawn = XRXBetween(s, o->minR, o->maxR) - d->momentum * 2 + (o->maxR - d->r);
            }
        }
        d->spreadX *= pow(0.4, ts);
        d->spreadY *= pow(0.7, ts);
        bool moved = d->momentum > 0;
        if (moved) {
            d->y += d->momentum * ts;
            d->x += d->momentumX * ts;
            if (d->y > s->height + d->r) { d->killed = true; continue; }
        }
        if (moved || d->isNew) {
            for (int k = i + 1; k < s->n && k < i + 70; k++) {
                XRXSimDrop *e = &s->drops[k];
                if (e->killed || d->r <= e->r || d->parent == e->id || e->parent == d->id) continue;
                double dx = e->x - d->x, dy = e->y - d->y;
                if (hypot(dx, dy) >= (d->r + e->r) * (0.45 + d->momentum * 0.0002 * ts)) continue;
                double merged = fmin(o->maxR, sqrt(d->r * d->r + e->r * e->r * 0.8));
                if (!s->raining) {
                    d->grow += merged - d->r;
                    d->momentumX += dx * 0.03;
                    d->run += e->r * 1.5;   // 多了点水，多溜一点、快一点
                    d->pace = fmin(75, fmax(d->pace, 18) * 1.06);
                    e->killed = true;
                    continue;
                }
                d->r = merged;
                d->momentumX += dx * 0.1;
                d->spreadX = d->spreadY = 0;
                e->killed = true;
                d->momentum = fmax(e->momentum, fmin(40, d->momentum + d->r * 0.05 + 1));
            }
        }
        d->isNew = false;
        if (s->raining) d->momentum = fmax(0, d->momentum - fmax(1, o->minR * 0.5 - d->momentum) * 0.1 * ts);
        d->momentumX *= pow(0.7, ts);
        if (moved && cleared) cleared(d->x, d->y, d->r);
        if (moved || d->spreadX > 0.01 || d->spreadY > 0.01) active = true;
    }
    int kept = 0;
    for (int i = 0; i < s->n; i++) if (!s->drops[i].killed) s->drops[kept++] = s->drops[i];
    for (int i = 0; i < added && kept < kXRXSimMax; i++) s->drops[kept++] = fresh[i];
    s->n = kept;
    return active;
}

int XRXSimWipe(XRXSim *s, double x, double y, double radius) {
    int kept = 0, gone = 0;
    for (int i = 0; i < s->n; i++) {
        XRXSimDrop d = s->drops[i];
        if (hypot(d.x - x, (d.y - y) / 1.5) < radius + d.r * 0.25) gone++;
        else s->drops[kept++] = d;
    }
    s->n = kept;
    return gone;
}
