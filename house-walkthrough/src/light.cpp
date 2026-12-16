// Static lighting for the room, in linear RGB. Two vertex layers keep the
// warm task lights switchable without tracing any rays in the viewer.
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <thread>
#include <vector>
#include <atomic>
using namespace std;
struct V {
 float x,y,z;
 float& operator[](int a){return (&x)[a];}
 V operator+(V a) const{return {x+a.x,y+a.y,z+a.z};}
 V operator-(V a) const{return {x-a.x,y-a.y,z-a.z};}
 V operator*(float s) const{return {x*s,y*s,z*s};}
 V operator*(V a) const{return {x*a.x,y*a.y,z*a.z};}
};
float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
V cross(V a,V b){return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
V unit(V a){return a*(1/sqrtf(max(1.e-16f,dot(a,a))));}
V low(V a,V b){return {min(a.x,b.x),min(a.y,b.y),min(a.z,b.z)};}
V high(V a,V b){return {max(a.x,b.x),max(a.y,b.y),max(a.z,b.z)};}
struct Tri{V a,b,c,m;};
vector<Tri> tri;
struct Node{V lo,hi;int start,end,left,right,axis;};
vector<Node> nodes;
int build(int start,int end){
 int idx=nodes.size();
 V l={1e4,1e4,1e4},h=l*(-1);
 for(int i=start;i<end;i++){auto &t=tri[i]; l=low(l,low(t.a,low(t.b,t.c)));h=high(h,high(t.a,high(t.b,t.c)));}
 V d=h-l;int k=d.x>d.y?0:1;if(d.z>d[k])k=2;
 nodes.push_back({l,h,start,end,0,0,k});
 if(end-start>7){
  int mid=(start+end)/2;
  nth_element(tri.begin()+start,tri.begin()+mid,tri.begin()+end,[k](Tri a,Tri b){return a.m[k]<b.m[k];});
  int left=build(start,mid),right=build(mid,end);
  nodes[idx].left=left; nodes[idx].right=right;
 }
 return idx;
}
float trace(V o,V dir,float limit){
 V inv={1/(dir.x+1e-14f),1/(dir.y+1e-14f),1/(dir.z+1e-14f)};
 int stack[80]={0},n=1;
 while(n){
  auto &b=nodes[stack[--n]];
  V a1=(b.lo-o)*inv,a2=(b.hi-o)*inv,l=low(a1,a2),h=high(a1,a2);
  if(max(0.f,max(l.x,max(l.y,l.z)))>min(limit,min(h.x,min(h.y,h.z))))continue;
  if(b.left){
   bool f=dir[b.axis]>0;stack[n++]=f?b.right:b.left;stack[n++]=f?b.left:b.right;continue;
  }
  for(int i=b.start;i<b.end;i++){
   auto &t=tri[i]; V r=cross(dir,t.c);float det=dot(t.b,r);
   if(fabsf(det)<1.e-12f)continue;
   V s=o-t.a;float u=dot(s,r)/det;if(u<0||u>1)continue;
   V q=cross(s,t.b);float v=dot(dir,q)/det;if(v<0||u+v>1)continue;
   float z=dot(t.c,q)/det;if(z>0.00015f&&z<limit)limit=z;
  }
 }
 return limit;
}
int main(int argc,char**argv){
 int nv,nt;fread(&nv,4,1,stdin);fread(&nt,4,1,stdin);
 vector<V> pos(nv),nor(nv),colors(nv*2);
 fread(pos.data(),12,nv,stdin);fread(nor.data(),12,nv,stdin);
 tri.reserve(nt);
 for(int i=0;i<nt;i++){int j[3];fread(j,4,3,stdin);V a=pos[j[0]],b=pos[j[1]],c=pos[j[2]];tri.push_back({a,b,c,(a+b+c)*(1.f/3)});}
 build(0,nt);for(auto&t:tri){t.b=t.b-t.a;t.c=t.c-t.a;}
 atomic<int> counter=0;
 int N=atoi(argv[1]);
 vector<V> samples;
 for(int k=0;k<N;k++){float r=sqrtf((k+.5f)/N);samples.push_back({r*cosf(k*2.39996323f),r*sinf(k*2.39996323f),sqrtf(1-r*r)});}
 auto worker=[&](){
  while(true){
   int first=counter.fetch_add(128);if(first>=nv)return;
   for(int i=first;i<min(nv,first+128);i++){
    V p=pos[i],n=nor[i],o=p+n*.0011f;
#ifdef APARTMENT
    if(p.y<-.01f||p.y>2.56f||p.x<-.39f||p.z<-.4f||p.z>19.18f){
      colors[2*i]=V{1,.991,.95}*(.76f+.17f*n.y-.057f*n.x);continue;
    }
#else
    if(p.x>4.35f||p.y<-.01f||p.z<-.01f||p.z>3.03f||p.x<-.01f||p.y>2.56f){colors[2*i]={.81,.81,.81};continue;}
#endif
    V x=unit(cross(n,abs(n.y)<.98f?V{0,1,0}:V{0,0,1})),y=cross(n,x);
    float ao=0;
    for(V s:samples){
     float d=trace(o,x*s.x+y*s.y+n*s.z,.85f);
     ao+=max(0.f,1.f-powf(d/.85f,.74f));
    }
    ao=clamp(1-1.11f*ao/N,.072f,1.f);
#ifdef APARTMENT
#include "../apartment/lighting.h"
#else
    float a=4.2f-p.x,b=1.69f-p.z,c=1.14f-p.y;
    float ds=a*a+b*b+c*c;
    float win=0;int M=max(8,N/2);
    if(a>0 && n.x*a+n.z*b+n.y*c+abs(n.z)*.43f+abs(n.y)>0){
     for(int k=0;k<M;k++){
      V d={a,c+2*((k+.5f)/M-.5f),b+.85f*(fmodf(k*.618034f+.5f,1.f)-.5f)};
      float nd=dot(d,n),len=sqrtf(dot(d,d));if(nd<=0)continue;
      if(trace(o,d*(1/len),len)>=len)win+=nd/(len*(.52f+len*len));
     }
     win*=1.95f/M;
    }
    float fill=(.418f+.147f*p.x/4.11f+.054f*n.y+.058f*n.x+.12f/(.65f+ds))*ao;
    V day=V{1.021,.992,.95}*fill+V{.83,.953,1.14}*win;
    if(p.y<.03f){
     // Light falloff under the worktop and diffuse daylight near the glazing.
     float under=clamp(min(1.13f-p.z,1.12f-abs(p.x-2.184f))*2.f,0.f,1.f);
     day=day*(1.f-.27f*under);
     float patch=expf(-.69f*(a*a+2.6f*b*b));
     day=day+V{.31f,.43f,.57f}*(patch*ao);
    }
    V light={0,0,0};
    auto strip=[&](V t,float intensity,V tint,float radius){
      V d=t-p;float r=dot(d,d);
      if(r>2.4f)return;
      float cosine=max(0.f,dot(n,d)/sqrtf(.0001f+r));
      float att=intensity/(1+r/(radius*radius));
      light=light+tint*(att*(.31f+.69f*cosine)*sqrtf(ao));
    };
    float desk=clamp(p.x,1.3f,3.09f);
    if(p.y>.74||p.z<.06)strip({desk,.807,.084},1.84,{1,.661,.273},.127);
    strip({desk,.85,.23},.22,{1,.71,.45},.33);
    if(p.x>2.72f&&p.z<1.73f){
     for(float h:{.72f,1.12f,1.54f})strip({3.98f,h,clamp(p.z,.17f,.91f)},.70,{1,.435,.086},.242);
     strip({3.81f,clamp(p.y,.1f,1.68f),.095f},1.11,{1,.476,.13},.156);
    }
    if(p.z>1.47)strip({.137f,clamp(p.y,.16f,1.33f),1.705f},.84,{1,.57,.23},.183);
    colors[2*i]=day;colors[2*i+1]=light;
#endif
   }
  }
 };
 vector<thread> threads;for(int j=0;j<min(10u,thread::hardware_concurrency());j++)threads.emplace_back(worker);
 for(auto&t:threads)t.join();
 fwrite(colors.data(),12,nv*2,stdout);
}
