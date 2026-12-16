// Vertex lighting for the apartment. Trace nearby window samples through
// the actual partitions, then add warm bounce around the task lights.
{
 float fill=(.651f+.08f*n.y-.043f*n.x+.019f*n.z)*ao;
 V day=V{1.018,.993,.94}*fill;
 V light={0,0,0};
 for(V window: {V{10.81,1.15,-.25},V{5.49,1.15,2.95},V{1.25,1.15,6.43},V{1.25,1.15,9.7},V{-.23,1.15,12.78},V{-.23,1.15,17.22},V{2.8,1.15,19.09}}){
    V delta=window-p;
    float dist=dot(delta,delta);
    if(dist>23)continue;
    int count=max(8,N/3);float weight=0;
    for(int k=0;k<count;k++){
      float u=fmodf(k*.618034f+.5f,1.f)-.5f;
      V d=delta;d.y+=2*((k+.5f)/count-.5f);
      if(window.z<0||window.z>18)d.x+=u*(window.z<0?1:2.26f);else d.z+=u;
      float c=dot(d,n),len=sqrtf(dot(d,d));
      if(c>0&&trace(o,d*(1/len),len)>=len)weight+=c/(len*(.5f+len*len));
    }
    day=day+V{.88f,.955f,1.19f}*(weight*1.99f/count);
 }
 auto pool=[&](V target,float amp,float scale,V col){
    V d=target-p;float s=dot(d,d);
    if(s>3.5)return;
    float c=max(.0f,dot(n,d)/sqrtf(.0001f+s));
    light=light+col*(amp*(.31f+.69f*c)*sqrtf(ao)/(1+s/(scale*scale)));
 };
 V tint={1,.625,.29};
 if(p.x>1.36&&p.x<5.64&&p.z>=5.1f&&p.z<=8.13f){
    pool({clamp(p.x,2.5f,4.32f),.84,8.05},1.42,.15,tint);
    for(float h:{.72f,1.12f,1.54f})pool({1.66f,h,clamp(p.z,7.22f,8.f)},.8,.24,{1,.46,.13});
    pool({5.45f,clamp(p.y,.16f,1.33f),6.43f},.81,.17,tint);
 }
 if(p.z>=8.25&&p.x<5.12)pool({clamp(p.x,2.22f,4.81f),1.49f,8.545f},2.4,.42,tint);
 if(p.z>10.9&&p.z<12.5&&p.x>6.25)pool({clamp(p.x,6.61f,8.f),1.38f,12.05f},.65,.51,{1,.85,.67});
 if(p.x<2&&p.z>16.9)pool({.779f,clamp(p.y,.43f,1.81f),18.04f},.82,.46,tint);
 if(p.z>11.8&&p.z<13.7)pool({clamp(p.x,1.64f,2.96f),1.61f,12.815f},1.13,.63,tint);
 for(V l:{V{12.59,1.061,1.132},V{12.59,1.061,3.376},V{6.34,1.29,4.788},V{6.12,.933,3.711},V{10.87,.98,4.67},V{12.58,1.89,6.36},V{11.24,1.92,10.22}})
   pool(l,1.16,.386,tint);
 colors[2*i]=day;colors[2*i+1]=light;
}
