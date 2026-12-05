// SPDX-License-Identifier: AGPL-3.0-only
// Test-only adapter to PushFPS a11d8803's unmodified CPU motion estimator.
#include "MotionBenchmark.h"
#include "veyra/portable/Motion.h"
#include "veyra/portable/Interpolate.h"
#include <chrono>
#include <cmath>
#include <future>
#include <memory>

namespace {
using namespace veyra::portable;
using Clock = std::chrono::steady_clock;
struct State { MotionField forward, backward; std::vector<float> f, b; };
double elapsed(Clock::time_point a, Clock::time_point b) { return std::chrono::duration<double, std::milli>(b-a).count(); }
Pyramid pyramid(const uint8_t *pixels, int width, int height) {
    Gray gray(width,height);
    for(size_t i=0;i<gray.px.size();++i) gray.px[i]=lumaOf(pixels+4*i);
    return Pyramid::of(std::move(gray),4);
}
void pack(const MotionField& field,std::vector<float>& out) {
    out.resize(field.vx.size()*2);
    for(size_t i=0;i<field.vx.size();++i) {
        // Match the portable renderer's 1/16-pixel vector texture precision.
        out[2*i]=std::clamp(std::round(field.vx[i]*16),-32768.f,32767.f)/16;
        out[2*i+1]=std::clamp(std::round(field.vy[i]*16),-32768.f,32767.f)/16;
    }
}
}
extern "C" void *fmotion_create() { try {return new State;} catch(...) {return nullptr;} }
extern "C" void fmotion_destroy(void *state) { delete static_cast<State*>(state); }
extern "C" FMotionResult fmotion_estimate(void *opaque,const uint8_t *a,const uint8_t *b,int32_t width,int32_t height,int32_t fast) {
    if(!opaque||!a||!b||width<=0||height<=0||width>4096||height>2160)return {};
    try {
        auto& s=*static_cast<State*>(opaque);
        const auto start=Clock::now();
        const auto pa=pyramid(a,width,height),pb=pyramid(b,width,height);
        const auto built=Clock::now();
        MotionSettings settings;settings.finestLevel=fast?2:1;
        MotionEstimator estimator(settings);
        auto backward=std::async(std::launch::async,[&]{return estimator.estimate(pb,pa,&s.backward);});
        auto forward=estimator.estimate(pa,pb,&s.forward);
        s.backward=backward.get();s.forward=std::move(forward);
        const auto done=Clock::now();
        pack(s.forward,s.f);pack(s.backward,s.b);
        return {s.forward.blocksX,s.forward.blocksY,s.forward.blockSize,s.forward.sceneCut||s.backward.sceneCut,
                s.f.data(),s.b.data(),elapsed(start,built),elapsed(built,done)};
    } catch(...) {return {};}
}
extern "C" FMotionQuality fmotion_quality(const uint8_t *a,const uint8_t *b,int32_t w,int32_t h) {
    if(!a||!b||w<=0||h<=0)return {};
    double squared=0,ssim=0,worst=0;size_t count=0,tiles=0;
    for(int y=0;y<h;y+=16)for(int x=0;x<w;x+=16){
        double sa=0,sb=0,saa=0,sbb=0,sab=0,absolute=0;int n=0;
        for(int j=y;j<std::min(y+16,h);++j)for(int i=x;i<std::min(x+16,w);++i){
            const size_t p=4*(size_t(j)*w+i);
            const double va=lumaOf(a+p),vb=lumaOf(b+p),d=va-vb;
            sa+=va;sb+=vb;saa+=va*va;sbb+=vb*vb;sab+=va*vb;absolute+=std::abs(d);squared+=d*d;++n;++count;
        }
        const double ma=sa/n,mb=sb/n,va=std::max(0.,saa/n-ma*ma),vb=std::max(0.,sbb/n-mb*mb),cov=sab/n-ma*mb;
        ssim+=((2*ma*mb+6.5025)*(2*cov+58.5225))/((ma*ma+mb*mb+6.5025)*(va+vb+58.5225));
        worst=std::max(worst,absolute/n);++tiles;
    }
    return {squared>0?10*std::log10(65025*double(count)/squared):100,ssim/tiles,worst};
}
extern "C" int fmotion_reference(void *state,const uint8_t *a,const uint8_t *b,uint8_t *out,int32_t w,int32_t h) {
    if(!state||!a||!b||!out||w<=0||h<=0)return 0;
    try {
        const auto& s=*static_cast<State*>(state);
        Bgra pa(w,h),pb(w,h),result;
        std::memcpy(pa.px.data(),a,pa.px.size());std::memcpy(pb.px.data(),b,pb.px.size());
        if(!interpolate(pa,pb,s.forward,s.backward,nullptr,0.5f,result))return 0;
        std::memcpy(out,result.px.data(),result.px.size());return 1;
    } catch(...) {return 0;}
}
