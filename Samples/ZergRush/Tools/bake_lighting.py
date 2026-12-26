"""Integrate the foundry skylight, ducts and furnace apertures with AdaEngine's GGX baker.

Run from the ZergRush checkout with NumPy. This exports lighting coefficients for the PBR
material model, independent of the visible skybox, the camera, and the screen resolution.
"""
from pathlib import Path
import json
import os
import sys
import numpy as np

root = Path(__file__).resolve().parents[1]
sdk = Path(os.environ.get('ADAENGINE_PACKAGE_PATH', root/'.local'/'sdk'/'AdaEngine'))
sys.path.insert(0, str(sdk/'Tools'/'3DAssets'))
import bake_ibl as ibl

def foundry(d):
    x, y, z = (d[...,i:i+1] for i in range(3))
    # Central steelworks, illuminated roof lattice, west and east louvres.
    ambient = np.array([.032, .027, .031])
    sky = np.array([.39, .60, .94])
    h = np.clip((y+.22)*1.32,0,1)
    arc = np.arctan2(z,x)
    steel = .08 + .23 * np.sin(12*arc)**2
    open_roof = np.clip((y-.21)*2.38,0,1)
    roof = np.where(np.abs(np.sin(8*arc))<.16, .12, 1)
    roof = np.where(np.abs(y-.825)<.014, .19, roof)
    field = ambient + h * sky * (steel + open_roof * roof * .97)
    # Smaller highlights stay distinct on machined edges and blend on weathered surfaces.
    hot = np.array([1.,.232,.057])
    strip = (np.abs(x)>.898)&(np.abs(y-.205)<.024)&(np.abs(z)<.38)
    field += np.where(strip, np.array([4.7,6.1,8.2]), 0)
    slat = (np.abs(x)>.90)&(np.abs(y-.055)<.12)&(np.cos(z*54)>.43)
    field += np.where(slat, hot * 1.18, 0)
    gate = (x*x+(y-.10)**2)/.025
    field += hot * (3.4 * np.exp(-gate*2.1) + 1.35 * np.exp(-((gate-.86)*8)**2))
    trench = np.exp(-((y+.32)*29)**2) * np.power(np.abs(x), 2)
    field += .98 * trench * hot
    return field

def bake():
    out = root/'Assets'/'Foundry'
    out.mkdir(exist_ok=True)
    specular = ibl.directions(192,96)
    coefs = {
        'brdf': ibl.brdf_lut(96,512),
        'irradiance': ibl.irradiance(ibl.directions(48,24),foundry,768),
        'specular': np.concatenate([ibl.specular(specular,i/5,foundry,384) for i in range(6)], axis=0)
    }
    manifest = dict(version=1,specularLevels=6)
    for name,value in coefs.items():
        assert np.isfinite(value).all() and (value>=0).all()
        file = out/(name+'.rgba16f')
        ibl.write_half(file,value)
        h,w = value.shape[:2]
        assert file.stat().st_size==w*h*8
        manifest[name] = dict(file=file.name,width=w,height=h)
        print(name,w,h,value.mean(axis=(0,1)),flush=True)
    (out/'Hall.ibl').write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8')

if __name__ == '__main__':
    ibl.self_test()
    bake()
