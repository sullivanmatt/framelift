// SPDX-License-Identifier: AGPL-3.0-only
#include <metal_stdlib>
using namespace metal;

bool reticle_inside(float2 at, constant float4* boxes, uint count) {
    for(uint i=0;i<count;++i) if(all(at>=boxes[i].xy)&&all(at<boxes[i].zw)) return true;
    return false;
}

float4 reticle_background(texture2d<float> source, uint2 at, float scale, constant float4* boxes, uint count) {
    if(!reticle_inside((float2(at)+0.5)*scale,boxes,count)) return source.read(at);
    const int2 last=int2(source.get_width()-1,source.get_height()-1);
    const int2 directions[4]={int2(-1,0),int2(1,0),int2(0,-1),int2(0,1)};
    float4 sum=0; float weight=0;
    for(uint d=0;d<4;++d) for(int step=1;step<=24;++step) {
        int2 p=clamp(int2(at)+directions[d]*step,int2(0),last);
        if(reticle_inside((float2(p)+0.5)*scale,boxes,count)) continue;
        float w=1.0/float(step);
        sum+=source.read(uint2(p))*w; weight+=w; break;
    }
    return weight>0 ? sum/weight : source.read(at);
}

kernel void fill_reticle(texture2d<float> y [[texture(0)]],texture2d<float> c [[texture(1)]],
    texture2d<float,access::write> outY [[texture(2)]],texture2d<float,access::write> outC [[texture(3)]],
    constant uint& count [[buffer(0)]],constant float4* boxes [[buffer(1)]],uint2 at [[thread_position_in_grid]]) {
    if(at.x>=outC.get_width()||at.y>=outC.get_height())return;
    for(uint k=0;k<4;++k) {
        uint2 p=at*2+uint2(k&1,k>>1);
        if(p.x<outY.get_width()&&p.y<outY.get_height())outY.write(reticle_background(y,p,1,boxes,count),p);
    }
    outC.write(reticle_background(c,at,2,boxes,count),at);
}

kernel void compose_reticle(texture2d<float> ay [[texture(0)]],texture2d<float> by [[texture(1)]],
    texture2d<float> fay [[texture(2)]],texture2d<float> fby [[texture(3)]],texture2d<float> gy [[texture(4)]],
    texture2d<float> ac [[texture(5)]],texture2d<float> bc [[texture(6)]],
    texture2d<float> fac [[texture(7)]],texture2d<float> fbc [[texture(8)]],texture2d<float> gc [[texture(9)]],
    texture2d<float,access::write> outY [[texture(10)]],texture2d<float,access::write> outC [[texture(11)]],
    constant uint& count [[buffer(0)]],constant float4* boxes [[buffer(1)]],uint2 at [[thread_position_in_grid]]) {
    if(at.x>=outC.get_width()||at.y>=outC.get_height())return;
    float held=0,showsSum=0;
    for(uint k=0;k<4;++k) {
        uint2 p=at*2+uint2(k&1,k>>1);
        if(p.x>=outY.get_width()||p.y>=outY.get_height())continue;
        float generated=gy.read(p).r;
        if(reticle_inside(float2(p)+0.5,boxes,count)) {
            float a=ay.read(p).r,b=by.read(p).r,fa=fay.read(p).r,fb=fby.read(p).r;
            float delta=fb-fa;
            float shows=clamp((b-a)*delta/(delta*delta+0.0001),0.0,1.0);
            generated=clamp((a+b)*0.5+shows*(generated-(fa+fb)*0.5),0.0,1.0);
            held+=1;showsSum+=shows;
        }
        outY.write(float4(generated),p);
    }
    float2 generated=gc.read(at).rg;
    if(held>0) {
        float2 restored=(ac.read(at).rg+bc.read(at).rg)*0.5
            +(showsSum/held)*(generated-(fac.read(at).rg+fbc.read(at).rg)*0.5);
        generated=mix(generated,clamp(restored,0.0,1.0),held*0.25);
    }
    outC.write(float4(generated,0,1),at);
}
