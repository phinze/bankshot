#!/usr/bin/env osascript -l JavaScript
// Generate swift/BankshotNotify/BankshotNotify.icns: a bank shot on felt,
// a cue ball's path off the cushion. Rerun after tweaking; the .icns is
// committed so builds don't need this.
//
//   osascript -l JavaScript scripts/make-notify-icon.js

ObjC.import("AppKit");
ObjC.import("Foundation");

function rgba(r, g, b, a) {
    return $.NSColor.colorWithCalibratedRedGreenBlueAlpha(r, g, b, a);
}

function circle(cx, cy, radius, color) {
    color.setFill;
    $.NSBezierPath.bezierPathWithOvalInRect($.NSMakeRect(cx - radius, cy - radius, radius * 2, radius * 2)).fill;
}

function drawIcon(size, path) {
    const img = $.NSImage.alloc.initWithSize($.NSMakeSize(size, size));
    img.lockFocus;

    const margin = size * 0.09;
    const side = size - margin * 2;
    const radius = side * 0.225;
    const bgRect = $.NSMakeRect(margin, margin, side, side);
    const bg = $.NSBezierPath.bezierPathWithRoundedRectXRadiusYRadius(bgRect, radius, radius);

    // Felt, darker toward the bottom.
    const felt = $.NSGradient.alloc.initWithStartingColorEndingColor(
        rgba(0.07, 0.42, 0.30, 1.0), rgba(0.03, 0.24, 0.17, 1.0));
    felt.drawInBezierPathAngle(bg, -90);

    // The cushion along the top edge, clipped to the squircle.
    $.NSGraphicsContext.currentContext.saveGraphicsState;
    bg.addClip;
    const railH = side * 0.13;
    rgba(0.36, 0.20, 0.10, 1.0).setFill;
    $.NSBezierPath.fillRect($.NSMakeRect(margin, margin + side - railH, side, railH));
    rgba(0.02, 0.18, 0.12, 1.0).setFill;
    $.NSBezierPath.fillRect($.NSMakeRect(margin, margin + side - railH - side * 0.025, side, side * 0.025));
    $.NSGraphicsContext.currentContext.restoreGraphicsState;

    // The shot: up from the lower left, off the cushion, down to the right.
    const bounceY = margin + side - railH - side * 0.03;
    const start = $.NSMakePoint(margin + side * 0.20, margin + side * 0.20);
    const bounce = $.NSMakePoint(margin + side * 0.50, bounceY);
    const end = $.NSMakePoint(margin + side * 0.74, margin + side * 0.36);
    // Drawn as dots, so it reads as a path rather than a string.
    const dotR = Math.max(0.6, side * 0.022);
    const gap = Math.max(dotR * 3, side * 0.07);
    const legs = [[start, bounce], [bounce, end]];
    for (const [a, b] of legs) {
        const len = Math.hypot(b.x - a.x, b.y - a.y);
        const n = Math.max(2, Math.floor(len / gap));
        for (let i = 0; i < n; i++) {
            const t = i / n;
            circle(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, dotR, rgba(1, 1, 1, 0.8));
        }
    }

    // A ghost of the ball where the shot began.
    const ghostR = side * 0.085;
    circle(start.x, start.y, ghostR, rgba(1, 1, 1, 0.18));

    // Cue ball where it lands, with a little shade and shine.
    const ballR = side * 0.115;
    circle(end.x + ballR * 0.12, end.y - ballR * 0.12, ballR, rgba(0, 0, 0, 0.25));
    circle(end.x, end.y, ballR, rgba(0.97, 0.96, 0.92, 1.0));
    circle(end.x - ballR * 0.35, end.y + ballR * 0.35, ballR * 0.28, rgba(1, 1, 1, 0.9));

    img.unlockFocus;
    const rep = $.NSBitmapImageRep.imageRepWithData(img.TIFFRepresentation);
    rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $.NSDictionary.dictionary)
        .writeToFileAtomically(path, true);
}

function run() {
    const fm = $.NSFileManager.defaultManager;
    const iconset = $.NSTemporaryDirectory().js + "BankshotNotify-" + $.NSUUID.UUID.UUIDString.js + ".iconset";
    fm.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(iconset, true, $(), $());

    for (const s of [16, 32, 128, 256, 512]) {
        drawIcon(s, `${iconset}/icon_${s}x${s}.png`);
        drawIcon(s * 2, `${iconset}/icon_${s}x${s}@2x.png`);
    }

    const out = "swift/BankshotNotify/BankshotNotify.icns";
    const task = $.NSTask.alloc.init;
    task.launchPath = "/usr/bin/iconutil";
    task.arguments = ["-c", "icns", iconset, "-o", out];
    task.launch;
    task.waitUntilExit;
    return task.terminationStatus === 0 ? `wrote ${out} (iconset in ${iconset})` : "iconutil failed";
}
