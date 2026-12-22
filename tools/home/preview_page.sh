S=/private/tmp/claude-501/s/047938522041/scratchpad; SDK=$(xcrun --sdk macosx --show-sdk-path); mkdir -p $S/stub $S/page; echo '#define jbroot(x) (x)' > $S/stub/roothide.h
cp App/Resources/* $S/page/; rm -f $S/page/v?.png
xcrun clang -target arm64-apple-ios16.0-macabi -isysroot $SDK -iframework $SDK/System/iOSSupport/System/Library/Frameworks -DXRX_DEBUG=1 -fobjc-arc -O1 -I$S/stub -IApp -IShared -ITweak -IEffects -framework UIKit -framework Metal -framework CoreLocation -framework MetalPerformanceShaders -framework QuartzCore -framework CoreGraphics -framework CoreText -framework Foundation tools/home/preview_page.m App/XRXPreviewController.m App/XRXPreviewPanel.m App/XRXPaper.m App/XRXOutside.m App/XRXHomeWords.m App/XRXWallLight.m Shared/XRXAfterRain.m Shared/XRXWeatherState.m Shared/XRXCondition.m Shared/XRXSunMoon.m Shared/XRXNow.m Shared/XRXLang.m Shared/XRXFlash.m Shared/XRXStorm.m Shared/XRXShadowMath.m Effects/XRXIconLightCore.m Effects/XRXRainCore.m Effects/XRXSnowCore.m Effects/XRXFogCore.m Effects/XRXDropCore.m Effects/XRXDropRender.m Effects/XRXDropSim.m Tweak/XRXDebug.m -o $S/page/pv 2>&1 | grep -E "error|Undefined|\"_" -A3
$S/page/pv $S/page 2>&1 | grep -v "^$" | tail -8
python3 -c "
from PIL import Image
f=[Image.open('$S/page/v%d.png'%i).convert('RGB').resize((430,932)) for i in range(4)]; o=Image.new('RGB',(1750,932))
for n,i in enumerate(f): o.paste(i,(n*440,0))
o.save('$S/v.png')"
