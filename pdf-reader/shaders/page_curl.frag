#version 460 core
// A page wrapped around a cylinder. For every screen pixel we work backwards
// to the point of paper that is visible there.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSpine;   // top of the spine, in canvas pixels
uniform vec2 uPage;    // size of one page
uniform vec2 uFold;    // a point on the cylinder axis, in page coordinates
uniform vec2 uNormal;  // unit vector from the axis toward the lifted side
uniform float uRadius;
uniform float uSpread; // 1: two pages side by side
uniform float uRtl;    // 1: bound on the right

uniform sampler2D uFront; // the turning page
uniform sampler2D uBack;  // its reverse side (two-page spread only)
uniform sampler2D uUnder; // the page revealed beneath it
uniform sampler2D uLeft;  // the resting left page (two-page spread only)

out vec4 fragColor;

const float PI = 3.14159265359;

bool onPage(vec2 q) {
  return q.x >= 0.0 && q.x <= uPage.x && q.y >= 0.0 && q.y <= uPage.y;
}

vec2 uvAt(vec2 q) {
  vec2 uv = clamp(q / uPage, 0.0, 1.0);
  if (uRtl > 0.5) uv.x = 1.0 - uv.x;
  return uv;
}

// A macro, because shader compilers reject samplers as function arguments.
#define sampleAt(s, q) texture(s, uvAt(q)).rgb

// q is in the turning page's own coordinates, so on the reverse it reads mirrored.
vec3 reverseSide(vec2 q) {
  if (uSpread > 0.5) return sampleAt(uBack, vec2(uPage.x - q.x, q.y));
  return mix(sampleAt(uFront, q), vec3(0.96, 0.95, 0.92), 0.86); // show-through
}

float boxDistance(vec2 q) {
  return length(max(max(-q, q - uPage), 0.0));
}

void main() {
  vec2 p = FlutterFragCoord().xy - uSpine;
  if (uRtl > 0.5) p.x = -p.x;

  float r = max(uRadius, 0.001);
  float d = dot(p - uFold, uNormal);

  // Upper half of the cylinder, then the flap lying flat on top: both show the reverse.
  float s = -1.0;
  if (d > 0.0 && d <= r) s = r * (PI - asin(d / r));
  else if (d <= 0.0) s = PI * r - d;
  if (s >= 0.0) {
    vec2 q = p + uNormal * (s - d);
    if (onPage(q)) {
      float light = d > 0.0 ? 0.80 + 0.20 * cos(asin(d / r)) + 0.06 * sin(2.0 * asin(d / r))
                            : 1.0 - 0.06 * exp(d / r);
      fragColor = vec4(reverseSide(q) * light, 1.0);
      return;
    }
  }

  // Lower half of the cylinder: still the front.
  if (d > 0.0 && d <= r) {
    float a = asin(d / r);
    vec2 q = p + uNormal * (r * a - d);
    if (onPage(q)) {
      fragColor = vec4(sampleAt(uFront, q) * (1.0 - 0.32 * pow(d / r, 2.0)), 1.0);
      return;
    }
  }

  // Shadow the lifted flap casts on whatever lies flat below it.
  float flapS = PI * r - min(d, 0.0);
  float near = boxDistance(p + uNormal * (flapS - d));
  float flapShadow = d <= 0.0 ? 0.28 * (1.0 - smoothstep(0.0, r * 1.2 + 1.0, near)) : 0.0;

  bool onRight = onPage(p);
  if (d <= 0.0 && onRight) {
    fragColor = vec4(sampleAt(uFront, p) * (1.0 - flapShadow), 1.0);
    return;
  }
  if (onRight) {
    float shade = 0.42 * (1.0 - smoothstep(0.0, r * 2.6 + 1.0, d - r * 0.4));
    fragColor = vec4(sampleAt(uUnder, p) * (1.0 - max(shade, 0.0)), 1.0);
    return;
  }
  vec2 l = vec2(p.x + uPage.x, p.y);
  if (uSpread > 0.5 && onPage(l)) {
    float gutter = 0.18 * (1.0 - smoothstep(0.0, uPage.x * 0.06, -p.x));
    fragColor = vec4(sampleAt(uLeft, l) * (1.0 - max(flapShadow, gutter)), 1.0);
    return;
  }
  fragColor = vec4(0.0, 0.0, 0.0, flapShadow);
}
