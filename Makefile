SDK := $(shell xcrun --sdk iphoneos --show-sdk-path)

TouchMod.dylib: TouchMod.m
	clang -arch arm64 -isysroot $(SDK) -miphoneos-version-min=13.0 \
		-fobjc-arc -Wno-deprecated-declarations -dynamiclib -framework UIKit -framework Foundation \
		-install_name @executable_path/Frameworks/TouchMod.dylib \
		-o TouchMod.dylib TouchMod.m
	codesign -f -s - TouchMod.dylib

clean:
	rm -f TouchMod.dylib
