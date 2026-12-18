#!/usr/bin/env python3
"""Offline-only source-art tracing; app runtime uses native CoreGraphics PDF.

Reproduce in an external virtualenv with vtracer==0.6.12 pillow==12.0.0.
No helper package or Python interpreter is bundled with Mac Beats.
"""
from __future__ import annotations
import argparse, hashlib, json, re, zlib
from pathlib import Path
import xml.etree.ElementTree as ET

QUALITIES = {
    1: dict(filter_speckle=10, color_precision=5, layer_difference=30, length_threshold=5.0),
    2: dict(filter_speckle=6, color_precision=6, layer_difference=22, length_threshold=4.5),
    3: dict(filter_speckle=4, color_precision=6, layer_difference=16, length_threshold=4.0),
    4: dict(filter_speckle=3, color_precision=7, layer_difference=12, length_threshold=3.5),
    5: dict(filter_speckle=2, color_precision=7, layer_difference=8, length_threshold=3.5),
}
def pdf_path(data):
    tokens = re.findall(r"[A-Za-z]|[-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[eE][-+]?\d+)?", data)
    output=[]; i=0; command=None
    counts={'M':2,'L':2,'C':6}
    while i<len(tokens):
        if tokens[i].isalpha():command=tokens[i];i+=1
        if command=='Z':output.append('h');command=None;continue
        if command not in counts:raise ValueError('Unsupported trace command '+str(command))
        n=counts[command];args=tokens[i:i+n]
        if len(args)!=n or any(x.isalpha() for x in args):raise ValueError('Malformed vector trace')
        output.append(' '.join(args)+' '+{'M':'m','L':'l','C':'c'}[command]);i+=n
        if command=='M':command='L'
    return '\n'.join(output)
def svg_page(path):
    root=ET.parse(path).getroot();w=float(root.attrib['width']);h=float(root.attrib['height'])
    content=['q',f'{443.5/w:.8f} 0 0 {-443.5/h:.8f} 0 443.5 cm'];count=segments=0
    for node in root:
        if node.tag.rsplit('}',1)[-1]!='path':raise ValueError('Only authored vector paths are permitted')
        fill=node.attrib['fill'];assert re.fullmatch(r'#[0-9A-Fa-f]{6}',fill)
        rgb=[int(fill[i:i+2],16)/255 for i in (1,3,5)]
        match=re.fullmatch(r'translate\(([-+.0-9]+)[ ,]+([-+.0-9]+)\)',node.attrib.get('transform','translate(0,0)'))
        if not match:raise ValueError('Unexpected trace transform')
        x,y=match.groups();d=node.attrib['d']
        content.extend(['q',f'1 0 0 1 {x} {y} cm',' '.join(f'{v:.6f}' for v in rgb)+' rg',pdf_path(d),'f','Q'])
        count+=1;segments+=len(re.findall('[MCLZ]',d))
    content.append('Q');return '\n'.join(content).encode(),count,segments

def vector_pdf(pages,path):
    objects=[b'<< /Type /Catalog /Pages 2 0 R >>',None]
    kids=[]
    for content in pages:
        n=len(objects)+1;kids.append(f'{n} 0 R')
        objects.append(f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 443.5 443.5] /Resources << >> /Contents {n+1} 0 R >>'.encode())
        compressed=zlib.compress(content,9)
        objects.append(f'<< /Length {len(compressed)} /Filter /FlateDecode >>\nstream\n'.encode()+compressed+b'\nendstream')
    objects[1]=f'<< /Type /Pages /Count {len(pages)} /Kids [{" ".join(kids)}] >>'.encode()
    data=bytearray(b'%PDF-1.4\n%MacBeats native vector pose source\n');offsets=[0]
    for i,obj in enumerate(objects,1):offsets.append(len(data));data.extend(f'{i} 0 obj\n'.encode()+obj+b'\nendobj\n')
    offset=len(data);data.extend(f'xref\n0 {len(objects)+1}\n0000000000 65535 f \n'.encode())
    for pos in offsets[1:]:data.extend(f'{pos:010d} 00000 n \n'.encode())
    data.extend(f'trailer\n<< /Size {len(objects)+1} /Root 1 0 R >>\nstartxref\n{offset}\n%%EOF\n'.encode());path.write_bytes(data)

def main():
    from PIL import Image
    import vtracer
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('atlas',type=Path);parser.add_argument('output',type=Path)
    parser.add_argument('--quality',type=int,choices=range(1,6),default=4)
    parser.add_argument('--work',type=Path,required=True)
    args=parser.parse_args();args.work.mkdir(parents=True,exist_ok=True);args.output.parent.mkdir(parents=True,exist_ok=True)
    im=Image.open(args.atlas).convert('RGBA');assert im.size==(1774,887)
    pages=[];frames=[]
    for i in range(8):
        col,row=i%4,i//4;w,h=im.size
        crop=im.crop((w*col//4,h*row//2,w*(col+1)//4,h*(row+1)//2))
        # Discard invisible exterior RGB instead of promoting alpha-edge noise
        # to opaque paths. Traced antialiasing is supplied by native curves.
        alpha=crop.getchannel('A').point(lambda a:255 if a>=128 else 0);crop.putalpha(alpha)
        png=args.work/f'pose-{i}.png';svg=args.work/f'pose-{i}.svg';crop.save(png)
        vtracer.convert_image_to_svg_py(str(png),str(svg),colormode='color',hierarchical='stacked',mode='spline',
            corner_threshold=60,max_iterations=10,splice_threshold=45,path_precision=2,**QUALITIES[args.quality])
        page,paths,segments=svg_page(svg);pages.append(page)
        frames.append({'pose':i,'paths':paths,'segments':segments,'svgBytes':svg.stat().st_size})
    vector_pdf(pages,args.output)
    report={'sourceSHA256':hashlib.sha256(args.atlas.read_bytes()).hexdigest(),'outputSHA256':hashlib.sha256(args.output.read_bytes()).hexdigest(),
        'outputBytes':args.output.stat().st_size,'quality':args.quality,'settings':QUALITIES[args.quality],'frames':frames,
        'runtime':'Eight native PDF vector pages; no embedded images, font or runtime tracing dependency.',
        'tools':{'vtracer':'0.6.12','pillow':'12.0.0'},'source':'Reference-led generated eight-pose atlas; tracing preserves composition, does not add missing original detail.'}
    args.output.with_suffix('.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'quality':args.quality,'pdfBytes':report['outputBytes'],'totalPaths':sum(x['paths'] for x in frames),'maxPosePaths':max(x['paths'] for x in frames)}))
if __name__=='__main__':main()
