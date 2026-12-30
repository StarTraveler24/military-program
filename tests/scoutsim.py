import math
class Turtle:
    LUA = '''turtleApi = function(host) local t = {} for _, k in ipairs { "forward", "up", "down", "turnLeft", "turnRight", "detectDown", "getFuelLevel", "select", "refuel" } do
      t[k] = function(...) local r = host.turtle(k) os.startTimer(k:find("turn") and 0.4 or 0.4) if k ~= "detectDown" and k ~= "getFuelLevel" then
        local id = os.startTimer(0.4) repeat local e, i = coroutine.yield("timer") until i == id end return r end end return t end'''
    def __init__(s, x, y, z, ground): s.x, s.y, s.z, s.d, s.fuel, s.ground = x, y, z, 2, 5000, ground   # 0 N 1 E 2 S 3 W
    def solid(s, x, y, z): return y <= s.ground(x, z)[0]
    def op(s, k):
        if k == "getFuelLevel": return s.fuel
        if k == "detectDown": return s.solid(s.x, s.y - 1, s.z)
        if k == "turnLeft": s.d = (s.d - 1) % 4; return True
        if k == "turnRight": s.d = (s.d + 1) % 4; return True
        if k in ("select", "refuel"): return True
        dx, dy, dz = {"up": (0, 1, 0), "down": (0, -1, 0)}.get(k) or [(0, 0, -1), (1, 0, 0), (0, 0, 1), (-1, 0, 0)][s.d]
        if s.solid(s.x + dx, s.y + dy, s.z + dz) or s.fuel <= 0: return False
        s.x += dx; s.y += dy; s.z += dz; s.fuel -= 1; return True
    def scan(s, r):
        out = []
        for dx in range(-8, 9):
            for dz in range(-8, 9):
                top, b = s.ground(s.x + dx, s.z + dz)
                for y in range(s.y - 8, min(top, s.y + 8) + 1): out.append({"name": b, "x": dx, "y": y - s.y, "z": dz, "tags": []})
        return out
