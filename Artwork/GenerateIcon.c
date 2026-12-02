// Run from the project root. Render a rounded gradient tile with a phone and usage chart.
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <math.h>
#include <zlib.h>
static void u32(FILE *f,uint32_t x){ for(int i=3;i>=0;i--) fputc((x>>(8*i))&255,f); }
static void chunk(FILE *f,const char *tag,unsigned char *data,size_t n){ u32(f,n); fwrite(tag,1,4,f); if(n) fwrite(data,1,n,f); uLong c=crc32(0,(const Bytef*)tag,4); if(n)c=crc32(c,data,n); u32(f,c); }
static int rounded(double x,double y,double l,double t,double w,double h,double r){ double a=fmax(fabs(x-l-w/2)-w/2+r,0), b=fmax(fabs(y-t-h/2)-h/2+r,0);return a*a+b*b<=r*r; }
static int render(int n,const char *path){ size_t stride=1+4*n,size=stride*n; unsigned char *raw=calloc(1,size); if(!raw)return 1;
 for(int y=0;y<n;y++)for(int x=0;x<n;x++){double rgb[3]={0};int hits=0;for(int j=0;j<4;j++)for(int i=0;i<4;i++){double a=(x+(i+.5)/4)/n,b=(y+(j+.5)/4)/n;if(!rounded(a,b,0,0,1,1,.22))continue; hits++;double k=(a+b)*.5;double c[]={156-61*k,212-49*k,255-12*k};
 if(rounded(a,b,.273,.131,.454,.738,.079)){c[0]=29;c[1]=55;c[2]=57;}
 if(rounded(a,b,.305,.166,.39,.668,.055)){c[0]=244;c[1]=251;c[2]=236;}
 if(rounded(a,b,.428,.18,.144,.035,.017)){c[0]=29;c[1]=55;c[2]=57;}
 double dx=a-.5,dy=b-.51;
 if(hypot(dx,dy)<.151){c[0]=36;c[1]=105;c[2]=220;}
 if(dx>=0 && dy<0 && hypot(dx-.022,dy+.022)<.151){c[0]=255;c[1]=155;c[2]=76;}
 if(rounded(a,b,.431,.784,.138,.021,.01)){c[0]=29;c[1]=55;c[2]=57;}
 for(int s=0;s<3;s++)rgb[s]+=c[s];} unsigned char *p=raw+y*stride+1+4*x;for(int s=0;s<3;s++)p[s]=hits?round(rgb[s]/hits):0;p[3]=round(255.*hits/16);}
 uLongf len=compressBound(size);unsigned char *packed=malloc(len);if(!packed||compress2(packed,&len,raw,size,9)!=Z_OK)return 1; FILE *f=fopen(path,"wb");if(!f)return 1; fwrite("\x89PNG\r\n\x1a\n",1,8,f);unsigned char hdr[]={0,0,n>>8,n&255,0,0,n>>8,n&255,8,6,0,0,0};chunk(f,"IHDR",hdr,13);chunk(f,"IDAT",packed,len);chunk(f,"IEND",NULL,0);free(raw);free(packed);return fclose(f)!=0;}
int main(void){return render(29,"Sources/Preferences/Resources/icon.png")||render(58,"Sources/Preferences/Resources/icon@2x.png")||render(87,"Sources/Preferences/Resources/icon@3x.png")||render(512,"Artwork/package-icon.png");}
