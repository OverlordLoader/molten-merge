# Brass claw • integration and contact test

Use the claw as one movable parent with five child images. The orb is a separate game object. The grip changes by rotating the two prongs around their own shoulder bearings. The top post runs behind the score plate, including the section that the plate hides.

## Native placement

Coordinates use the top left of the 852 × 1846 frame as the origin. Local anchors are pixel offsets from the upper left of each PNG. Retain the transparent padding to preserve the pivot offsets.

| Part | Depth | Top left | PNG size | Local anchor | Frame anchor |
|---|---:|---|---|---|---|
 | claw_post | 20 | 393, -2 | 65 × 195 | 32.5, 2 | 425.5, 0 | 
 | claw_mount | 21 | 375, 173 | 101 × 114 | 50.5, 11 | 425.5, 184 | 
 | claw_left | 22 | 326, 212 | 72 × 151 | 58.5, 23 | 384.5, 235 | 
 | claw_right | 23 | 453, 212 | 72 × 151 | 13.5, 23 | 466.5, 235 | 
 | claw_hub | 24 | 408, 195 | 35 × 66 | 17.5, 33 | 425.5, 228 | 

## Seating an orb

Use the visible solid diameter in native pixels. Exclude transparent padding and additive glow. The three preset sizes use the following transforms. Positive angles rotate clockwise on a canvas with y increasing downward.

| Diameter | Orb centre | Left angle | Right angle |
|---:|---|---:|---:|
| 78 | 425.5, 340.06 | −9.29784° | +9.29784° |
| 94 | 425.5, 339.90 | −4.93376° | +4.93376° |
| 112 | 425.5, 339.00 | 0° | 0° |

1. Use `pose(diameter)` from `source/claw.cjs` for a continuous size from 78 through 112 px. The solution also appears below for engines without Node.js.
2. Translate to each frame anchor. Rotate the left and right images in opposite directions. Draw each PNG at the negative of its local anchor. Draw the other three parts without rotation.
3. Draw the held sprite over the contact pads at the returned centre. The pads extend slightly underneath the orb so their ends remain concealed. The HUD renders above the mechanism.
4. Move the assembly by applying one translation to all five images and the held sprite. On release, transfer the transformed orb centre to the simulation. Detach the orb before opening the jaws.
5. A level with a different release lane can move the whole group. Keep clearance for the full arm width. Outside the tested size range, verify a new grip geometry before using it.

```js
// Inputs are in native pixels. Angles in this snippet are radians.
function seat(diameter) {
  const a = Math.asin((41 - diameter / 2) / Math.hypot(15, 104))
          + Math.atan2(15, 104)
  return {
    left: -a,
    right: a,
    x: 425.5,
    y: 235 + 104 * Math.cos(a) + 15 * Math.sin(a)
  }
}
```

## Reproduce the test

From the installed kit directory, run the command below with a fresh output filename. Omitting the filename runs the numeric checks alone.

```sh
node source/claw.cjs grip-registration.png
```

The inspection graphic uses thin cyan circles to show contact on the three preset diameters. The numeric test checks 137 diameters in 0.25 px increments. It requires bilateral contact, verifies the pad contact points within 0.01 px, and checks that only the pads enter the test circles at alpha 128 or higher. The test covers static placement. It makes no claim about collision physics, release timing or the vertical crop on a particular device.

## Source and differences

The new master in `source/masters/claw.png` supplies the painted piston and curved brass links. The build separates the bearings, reconstructs the barrel beneath them, and adds independently shaded grip pads and a telescoping post. The post uses the `brass` and `steel` stop arrays in `source/claw.cjs` with deterministic surface grain. The rasterizer averages 25 samples per output pixel and clears RGB where alpha is zero.

The mechanism has larger circular elbow plates with visible fasteners, a taller illuminated insert and more distinct curved brass tips than the reference. Its post is rigid. No chain links were present in the visible target. The two shoulder rotations are independent. The smaller elbow rivets stay fixed within each prong.
