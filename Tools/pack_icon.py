from pathlib import Path
import struct
def block(tag,data):
 return tag.encode()+struct.pack('>I',8+len(data))+data
tags={'icp4':'16x16','ic11':'16x16@2x','icp5':'32x32','ic12':'32x32@2x','ic07':'128x128','ic13':'128x128@2x','ic08':'256x256','ic14':'256x256@2x','ic09':'512x512','ic10':'512x512@2x'}
Path('Resources/AppIcon.icns').write_bytes(block('icns',b''.join(block(tag,Path('build/AppIcon.iconset/icon_'+name+'.png').read_bytes()) for tag,name in tags.items())))
