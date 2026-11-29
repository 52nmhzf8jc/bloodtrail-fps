local TAG = "[FlatLoadout] "
local function log(s) print(TAG .. tostring(s) .. "\n") end

local IDLE_R = { loc = { X = 52.0, Y = 19.0, Z = -24.0 }, rot = { Pitch = -35.0, Yaw = -8.0, Roll = 0.0 } }
local IDLE_L = { loc = { X = 52.0, Y = -19.0, Z = -22.0 }, rot = { Pitch = -35.0, Yaw = 8.0, Roll = 0.0 } }
local PISTOL_R = { loc = { X = 58.0, Y = 11.0, Z = -23.0 }, rot = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 } }
local RIFLE_R = { loc = { X = 36.0, Y = 12.0, Z = -21.0 }, rot = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 } }
local MELEE_R = { loc = { X = 46.0, Y = 16.0, Z = -20.0 }, rot = { Pitch = -10.0, Yaw = 0.0, Roll = 0.0 } }

local EYE_STAND = 168.0
local EYE_CROUCH = 112.0
local SPEED_WALK = 320.0
local SPEED_SPRINT = 580.0
local SPEED_CROUCH = 165.0

local LOADOUT = {
    { prop = "ActorrefSidearm", holster = "HolsterSidearmCRight" },
    { prop = "ActorrefLongA", holster = "HolsterLongABack" },
    { prop = "ActorrefLongB", holster = "HolsterLongBLeft" },
    { prop = "KnifeRef", holster = "HolsterKnife" },
}

local NAMES = {
    bp_skel_glock = "Glock",
    bp_skel_92fs = "92FS",
    bp_skel_ak = "AK",
    bp_skelarnew = "AR-10",
    bp_skel_shotgun = "Shotgun",
    bp_skel_vector = "Vector",
    bp_huntingknife_v3 = "Hunting Knife",
    batbp = "Bat",
    ballpeenbp = "Ball Peen",
    brassknucklesbp = "Brass Knuckles",
    conduitbp = "Conduit",
    sledgehammerbp = "Sledgehammer",
    wendigosshankbp = "Shank",
    screwdrivergoodbp = "Screwdriver",
    bp_screwdriver_v2 = "Screwdriver",
    icepickbp_v2 = "Ice Pick",
    bp_physpipebomb = "Pipe Bomb",
    dagger = "Dagger",
}

local RIFLES = { bp_skel_ak = true, bp_skelarnew = true, bp_skel_shotgun = true, bp_skel_vector = true }
local PISTOLS = { bp_skel_glock = true, bp_skel_92fs = true }

local extras = {}
local menuOpen = false
local busy = false
local current = nil
local arming = false
local holdArmedUntil = 0
local watchHidden = false
local mode = "idle"
local crouchToggle = false
local hooked = false
local dumped = false
local lastSig = ""
local eye = EYE_STAND
local speed = SPEED_WALK
local bobT = 0.0
local bobAmt = 0.0
local poseR = { loc = { X = IDLE_R.loc.X, Y = IDLE_R.loc.Y, Z = IDLE_R.loc.Z }, rot = { Pitch = IDLE_R.rot.Pitch, Yaw = IDLE_R.rot.Yaw, Roll = 0.0 } }
local poseL = { loc = { X = IDLE_L.loc.X, Y = IDLE_L.loc.Y, Z = IDLE_L.loc.Z }, rot = { Pitch = IDLE_L.rot.Pitch, Yaw = IDLE_L.rot.Yaw, Roll = 0.0 } }
local targetR = IDLE_R
local targetL = IDLE_L
local leftLocked = nil

local function valid(o)
    return o ~= nil and o.IsValid ~= nil and o:IsValid()
end

local function safe(fn)
    local ok, err = pcall(fn)
    if not ok then log("error: " .. tostring(err)) end
end

local function later(ms, fn)
    ExecuteWithDelay(ms, function() ExecuteInGameThread(function() safe(fn) end) end)
end

local function now(fn)
    ExecuteInGameThread(function() safe(fn) end)
end

local function pawn()
    local p = FindFirstOf("FPS_VivePawnCharacter_C")
    if valid(p) then return p end
    return nil
end

local function className(o)
    local ok, n = pcall(function() return o:GetClass():GetFName():ToString() end)
    if ok and n then return n end
    return "?"
end

local function key(o)
    return (className(o):lower():gsub("_c$", ""))
end

local function pretty(o)
    local k = key(o)
    if NAMES[k] then return NAMES[k] end
    return (className(o):gsub("_C$", ""):gsub("^[Bb][Pp]_", ""):gsub("BP$", ""):gsub("_", " "))
end

local function get(p, name)
    local ok, v = pcall(function() return p[name] end)
    if ok and valid(v) then return v end
    return nil
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function isWeapon(o)
    if not valid(o) then return false end
    local k = key(o)
    return NAMES[k] ~= nil or k:find("skel_") ~= nil or k:find("knife") ~= nil
end

local function lerp(a, b, t) return a + (b - a) * t end

local function dot(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end

local function toLocal(fr, v)
    return { X = dot(v, fr.F), Y = dot(v, fr.R), Z = dot(v, fr.U) }
end

local function toWorld(fr, l)
    return {
        X = fr.F.X * l.X + fr.R.X * l.Y + fr.U.X * l.Z,
        Y = fr.F.Y * l.X + fr.R.Y * l.Y + fr.U.Y * l.Z,
        Z = fr.F.Z * l.X + fr.R.Z * l.Y + fr.U.Z * l.Z,
    }
end

local function blend(cur, tgt, t)
    cur.loc.X = lerp(cur.loc.X, tgt.loc.X, t)
    cur.loc.Y = lerp(cur.loc.Y, tgt.loc.Y, t)
    cur.loc.Z = lerp(cur.loc.Z, tgt.loc.Z, t)
    cur.rot.Pitch = lerp(cur.rot.Pitch, tgt.rot.Pitch, t)
    cur.rot.Yaw = lerp(cur.rot.Yaw, tgt.rot.Yaw, t)
    cur.rot.Roll = lerp(cur.rot.Roll, tgt.rot.Roll, t)
end

local function place(c, pose, snap)
    c:K2_SetRelativeLocationAndRotation(pose.loc, pose.rot, false, {}, true)
end

local function heldRight(p)
    local any = false
    pcall(function() any = p.RightMotionController:HasGrippedObjects() end)
    if not any then current = nil return nil end
    if valid(current) then return current end
    return get(p, "RighthndGrippedactor")
end

local function slots(p)
    local list = {}
    for _, s in ipairs(LOADOUT) do
        list[#list + 1] = { actor = get(p, s.prop), holster = s.holster, loadout = true }
    end
    local keep = {}
    for _, a in ipairs(extras) do if valid(a) then keep[#keep + 1] = a end end
    extras = keep
    for _, a in ipairs(extras) do
        if #list >= 9 then break end
        list[#list + 1] = { actor = a, loadout = false }
    end
    return list
end

local function grip(p, hand, other, sphere, on)
    p["Trigger Grip Or Drop"](p, hand, other, on, sphere)
end

local sockErr = {}

local function socketsOf(mesh)
    local out = {}
    if not valid(mesh) then return out end
    local ok, err = pcall(function()
        local arr = mesh:GetAllSocketNames()
        local n = #arr
        for i = 1, n do
            local e = arr[i]
            local v = e
            if type(e) == "userdata" and e.get then v = e:get() end
            out[#out + 1] = v:ToString()
        end
    end)
    if not ok then
        local k = tostring(err)
        if not sockErr[k] then sockErr[k] = true log("socket read failed: " .. k) end
    end
    return out
end

local function componentsOf(actor)
    local list = {}
    pcall(function()
        local cls = StaticFindObject("/Script/Engine.SceneComponent")
        local arr = actor:K2_GetComponentsByClass(cls)
        for i = 1, #arr do
            local e = arr[i]
            if type(e) == "userdata" and e.get then e = e:get() end
            if valid(e) then list[#list + 1] = e end
        end
    end)
    return list
end

local function meshOf(actor)
    local comps = componentsOf(actor)
    for _, c in ipairs(comps) do
        for _, n in ipairs(socketsOf(c)) do
            if n:sub(1, 6):lower() == "vrgrip" then return c end
        end
    end
    local best, bestN = actor.RootComponent, 0
    for _, c in ipairs(comps) do
        local list = socketsOf(c)
        local handish = false
        for _, n in ipairs(list) do if n:lower():find("hand_") or n:lower():find("watch") then handish = true end end
        if not handish and #list > bestN then best, bestN = c, #list end
    end
    return best
end

local function findSocket(mesh, prefixes)
    local list = socketsOf(mesh)
    for _, pre in ipairs(prefixes) do
        for _, s in ipairs(list) do
            if s:sub(1, #pre):lower() == pre:lower() then return s end
        end
    end
    return nil
end

local function alignSocketTo(actor, mesh, sock, worldLoc)
    pcall(function() actor:K2_DetachFromActor(1, 1, 1) end)
    local al = actor:K2_GetActorLocation()
    local off = { X = 0, Y = 0, Z = 0 }
    if sock then
        local sl = mesh:GetSocketLocation(FName(sock))
        off = { X = al.X - sl.X, Y = al.Y - sl.Y, Z = al.Z - sl.Z }
    end
    actor:K2_SetActorLocation({ X = worldLoc.X + off.X, Y = worldLoc.Y + off.Y, Z = worldLoc.Z + off.Z }, false, {}, true)
end

local function holsterFor(p, actor)
    for _, s in ipairs(slots(p)) do
        if s.loadout and same(s.actor, actor) then return get(p, s.holster) end
    end
    return nil
end

local aimFix = {}
local aim = nil

local function finite(v) return v == v and v ~= math.huge and v ~= -math.huge end

local function barrelAxis(mesh, prim)
    local muzzle = findSocket(mesh, { "Muzzle", "Barrel", "Bullet" })
    if not muzzle or not prim then return "F", 1 end
    local m = mesh:GetSocketLocation(FName(muzzle))
    local g = mesh:GetSocketLocation(FName(prim))
    local d = { X = m.X - g.X, Y = m.Y - g.Y, Z = m.Z - g.Z }
    local best, sign, bv = "F", 1, 0
    for _, ax in ipairs({ { "F", mesh:GetForwardVector() }, { "R", mesh:GetRightVector() }, { "U", mesh:GetUpVector() } }) do
        local v = dot(d, ax[2])
        if math.abs(v) > bv then best, sign, bv = ax[1], (v >= 0 and 1 or -1), math.abs(v) end
    end
    return best, sign
end

local function axisVec(mesh, axis, sign)
    local v
    if axis == "R" then v = mesh:GetRightVector() elseif axis == "U" then v = mesh:GetUpVector() else v = mesh:GetForwardVector() end
    return { X = v.X * sign, Y = v.Y * sign, Z = v.Z * sign }
end

local function vnorm(v)
    local l = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
    if l < 1e-6 then return nil end
    return { X = v.X / l, Y = v.Y / l, Z = v.Z / l }
end

local function vcross(a, b)
    return { X = a.Y * b.Z - a.Z * b.Y, Y = a.Z * b.X - a.X * b.Z, Z = a.X * b.Y - a.Y * b.X }
end

local function frameOfComp(c)
    local f, r, u = c:GetForwardVector(), c:GetRightVector(), c:GetUpVector()
    return { F = { X = f.X, Y = f.Y, Z = f.Z }, R = { X = r.X, Y = r.Y, Z = r.Z }, U = { X = u.X, Y = u.Y, Z = u.Z } }
end

local function upAxisVec(mesh, axis)
    local v
    if axis == "U" then v = mesh:GetForwardVector() else v = mesh:GetUpVector() end
    return { X = v.X, Y = v.Y, Z = v.Z }
end

function solveAim(actor)
    local p = pawn()
    if not p or not aim or not same(aim.actor, actor) or not same(current, actor) then return end
    local ctrl = p.RightMotionController
    local cam = p.VRReplicatedCamera
    local hf = frameOfComp(ctrl)
    local cf = frameOfComp(cam)
    local b = axisVec(aim.mesh, aim.axis, aim.sign)
    local u = upAxisVec(aim.mesh, aim.axis)
    local a1 = vnorm(toLocal(hf, b))
    local ul = toLocal(hf, u)
    if not a1 then return end
    local d = dot(ul, a1)
    local a2 = vnorm({ X = ul.X - a1.X * d, Y = ul.Y - a1.Y * d, Z = ul.Z - a1.Z * d })
    if not a2 then return end
    local a3 = vcross(a1, a2)
    local b1 = cf.F
    local b2 = cf.U
    local b3 = vcross(b1, b2)
    local function apply(v)
        local c1, c2, c3 = dot(a1, v), dot(a2, v), dot(a3, v)
        return { X = b1.X * c1 + b2.X * c2 + b3.X * c3, Y = b1.Y * c1 + b2.Y * c2 + b3.Y * c3, Z = b1.Z * c1 + b2.Z * c2 + b3.Z * c3 }
    end
    local wf = apply({ X = 1, Y = 0, Z = 0 })
    local wu = apply({ X = 0, Y = 0, Z = 1 })
    local rf = toLocal(cf, wf)
    local ru = toLocal(cf, wu)
    if not valid(kml) then kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end
    local r = kml:MakeRotFromXZ(rf, ru)
    if not (r.Pitch == r.Pitch and r.Yaw == r.Yaw and r.Roll == r.Roll) then return end
    aim.rot = { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }
    aimFix[aim.k] = aim.rot
    poseR.rot = { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }
    log(string.format("aim solved %s pitch %.1f yaw %.1f roll %.1f", aim.k, r.Pitch, r.Yaw, r.Roll))
end

local function poseFor(actor)
    local k = key(actor)
    if RIFLES[k] then return "rifle", RIFLE_R end
    if PISTOLS[k] then return "pistol", PISTOL_R end
    return "melee", MELEE_R
end

local function putAway(p, actor)
    if leftLocked then
        pcall(function() grip(p, p.LeftMotionController, p.RightMotionController, p.GrabSphereLeft, false) end)
        leftLocked = nil
    end
    local h = holsterFor(p, actor)
    p.GripHeld_R = false
    holdArmedUntil = os.clock() + 0.4
    current = nil
    grip(p, p.RightMotionController, p.LeftMotionController, p.GrabSphereRight, false)
    if h then
        later(40, function()
            if valid(actor) and valid(h) then
                pcall(function() actor.RootComponent:SetSimulatePhysics(false) end)
                actor:K2_AttachToComponent(h, FName("None"), 2, 2, 1, false)
            end
        end)
    end
    mode = "idle"
    targetR = IDLE_R
    targetL = IDLE_L
    aim = nil
end

local function handsArmed()
    return valid(current) or arming or os.clock() < holdArmedUntil
end

local function pinNow(p)
    local w = get(p, "WatchRef")
    if w then pcall(function() w:SetActorHiddenInGame(true) end) watchHidden = true end
    for _, n in ipairs({ "GraspingHandRight", "GraspingHandLeft" }) do
        local h = get(p, n)
        if h then
            pcall(function() h:SetActorEnableCollision(false) end)
            pcall(function() h.RootComponent:SetAllPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false) end)
            pcall(function() h.RootComponent:SetSimulatePhysics(false) end)
            pcall(function() h:SetActorHiddenInGame(true) end)
        end
    end
end

local function takeOut(p, actor)
    arming = true
    pinNow(p)
    local m, pose = poseFor(actor)
    mode = m
    targetR = pose
    poseR = { loc = { X = pose.loc.X, Y = pose.loc.Y, Z = pose.loc.Z }, rot = { Pitch = pose.rot.Pitch, Yaw = pose.rot.Yaw, Roll = pose.rot.Roll } }
    place(p.RightMotionController, poseR)
    local mesh = meshOf(actor)
    local socks = socketsOf(mesh)
    log(pretty(actor) .. " mesh " .. className(mesh) .. " comps " .. #componentsOf(actor) .. " sockets: " .. table.concat(socks, ", "))
    local prim = findSocket(mesh, { "VRGripRP", "VRGripP", "VRGrip", "Grip" })
    later(30, function()
        local q = pawn()
        if not q or not valid(actor) then arming = false return end
        local R = q.RightMotionController
        alignSocketTo(actor, mesh, prim, q.GrabSphereRight:K2_GetComponentLocation())
        grip(q, R, q.LeftMotionController, q.GrabSphereRight, true)
        local how = "game"
        if not R:HasGrippedObjects() then
            how = "direct"
            pcall(function()
                local ident = { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Translation = { X = 0.0, Y = 0.0, Z = 0.0 }, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
                if prim then
                    R:GripObjectByInterface(actor, ident, true, FName(prim), FName("None"), true)
                else
                    R:GripObjectByInterface(actor, actor:GetTransform(), false, FName("None"), FName("None"), false)
                end
            end)
        end
        arming = false
        if not R:HasGrippedObjects() then
            log("could not grip " .. pretty(actor) .. ", sending it back")
            local h = holsterFor(q, actor)
            if h then actor:K2_AttachToComponent(h, FName("None"), 2, 2, 1, false) end
            mode = "idle"
            targetR = IDLE_R
            return
        end
        log("grip method " .. how)
        q.GripHeld_R = true
        current = actor
        do
            local ax, sg = barrelAxis(mesh, prim)
            aim = { actor = actor, mesh = mesh, axis = ax, sign = sg, k = key(actor), base = pose }
            later(80, function() solveAim(actor) end)
        end
        log("took out " .. pretty(actor) .. " via " .. tostring(prim) .. " gripped=" .. tostring(q.RightMotionController:HasGrippedObjects()))
    end)
end

local function renderMenu(p)
    local held = heldRight(p)
    local lines = { "LOADOUT" }
    for i, s in ipairs(slots(p)) do
        if valid(s.actor) then
            lines[#lines + 1] = i .. "  " .. pretty(s.actor) .. (same(held, s.actor) and "  <" or "")
        end
    end
    if #lines == 1 then lines[#lines + 1] = "empty" end
    p:TextMessage(FText(table.concat(lines, "<br>")), 600.0)
end

local function closeMenu(p)
    menuOpen = false
    p:TextMessage(FText(" "), 0.05)
end

local function equip(i)
    if busy then return end
    local p = pawn()
    if not p then return end
    local s = slots(p)[i]
    if menuOpen then closeMenu(p) end
    if not s or not valid(s.actor) then return end
    busy = true
    local held = heldRight(p)
    if valid(held) then
        local was = same(held, s.actor)
        putAway(p, held)
        if was then busy = false return end
        later(160, function()
            local q = pawn()
            if q and valid(s.actor) then takeOut(q, s.actor) end
            busy = false
        end)
    else
        takeOut(p, s.actor)
        later(200, function() busy = false end)
    end
end

local prevCam = nil


local function camFrame(cam)
    local c = cam:K2_GetComponentLocation()
    local f = cam:GetForwardVector()
    local r = cam:GetRightVector()
    local u = cam:GetUpVector()
    return { C = { X = c.X, Y = c.Y, Z = c.Z }, F = { X = f.X, Y = f.Y, Z = f.Z }, R = { X = r.X, Y = r.Y, Z = r.Z }, U = { X = u.X, Y = u.Y, Z = u.Z } }
end


local kml = nil

local function yawOf(f) return math.deg(math.atan(f.Y, f.X)) end

local function wrap(d)
    while d > 180 do d = d - 360 end
    while d < -180 do d = d + 360 end
    return d
end

local function shift(comp, setter, a, b)
    local pos = comp:K2_GetComponentLocation()
    local rel = toLocal(a, { X = pos.X - a.C.X, Y = pos.Y - a.C.Y, Z = pos.Z - a.C.Z })
    local w = toWorld(b, rel)
    local np = { X = b.C.X + w.X, Y = b.C.Y + w.Y, Z = b.C.Z + w.Z }
    local hf = comp:GetForwardVector()
    local hu = comp:GetUpVector()
    local nf = toWorld(b, toLocal(a, { X = hf.X, Y = hf.Y, Z = hf.Z }))
    local nu = toWorld(b, toLocal(a, { X = hu.X, Y = hu.Y, Z = hu.Z }))
    if not valid(kml) then kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end
    local r = kml:MakeRotFromXZ(nf, nu)
    setter(np, { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll })
end

local function carryHand(hand, a, b)
    if not valid(hand) then return end
    local body = get(hand, "RootPhysics") or hand.RootComponent
    if not valid(body) then return end
    shift(body, function(np, nr) body:K2_SetWorldLocationAndRotation(np, nr, false, {}, true) end, a, b)
end

local function carryActor(actor, a, b)
    if not valid(actor) then return end
    local root = actor.RootComponent
    if not valid(root) then return end
    local sim = false
    pcall(function() sim = root:IsSimulatingPhysics(FName("None")) end)
    if not sim then return end
    shift(root, function(np, nr) actor:K2_SetActorLocationAndRotation(np, nr, false, {}, true) end, a, b)
end

local lockLog = {}
local restored = {}

local pinned = {}
local rest = {}
local restCount = {}

local function ctrlFrame(ctrl)
    local fr = frameOfComp(ctrl)
    local c = ctrl:K2_GetComponentLocation()
    fr.C = { X = c.X, Y = c.Y, Z = c.Z }
    return fr
end

local function sampleRest(propName, root, ctrl, still)
    if not still then restCount[propName] = 0 return end
    local av = nil
    pcall(function() av = root:GetPhysicsAngularVelocityInDegrees(FName("None")) end)
    if av and (math.abs(av.X) + math.abs(av.Y) + math.abs(av.Z)) > 8 then restCount[propName] = 0 return end
    restCount[propName] = (restCount[propName] or 0) + 1
    if restCount[propName] < 30 then return end
    local cf = ctrlFrame(ctrl)
    local hp = root:K2_GetComponentLocation()
    local hf, hu = root:GetForwardVector(), root:GetUpVector()
    local newRest = {
        pos = toLocal(cf, { X = hp.X - cf.C.X, Y = hp.Y - cf.C.Y, Z = hp.Z - cf.C.Z }),
        f = toLocal(cf, { X = hf.X, Y = hf.Y, Z = hf.Z }),
        u = toLocal(cf, { X = hu.X, Y = hu.Y, Z = hu.Z }),
    }
    local first = rest[propName] == nil
    rest[propName] = newRest
    restCount[propName] = 0
    if first then log(propName .. " rest pose learned") end
end

local function snapToRest(propName, root, ctrl)
    local r = rest[propName]
    if not r then return false end
    local cf = ctrlFrame(ctrl)
    local wp = toWorld(cf, r.pos)
    local wf = toWorld(cf, r.f)
    local wu = toWorld(cf, r.u)
    if not valid(kml) then kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end
    local rot = kml:MakeRotFromXZ(wf, wu)
    root:K2_SetWorldLocationAndRotation({ X = cf.C.X + wp.X, Y = cf.C.Y + wp.Y, Z = cf.C.Z + wp.Z }, { Pitch = rot.Pitch, Yaw = rot.Yaw, Roll = rot.Roll }, false, {}, true)
    return true
end

local function driveHand(p, propName, ctrl, dt, a, b, armed, still)
    local h = get(p, propName)
    if not h then return end
    local root = h.RootComponent
    if not valid(root) then return end
    if armed then
        if not pinned[propName] then
            pinned[propName] = true
            pcall(function() h:SetActorHiddenInGame(true) end)
            pcall(function() h:SetActorEnableCollision(false) end)
            pcall(function() root:SetAllPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false) end)
            pcall(function() root:SetSimulatePhysics(false) end)
            local snapped = false
            pcall(function() snapped = snapToRest(propName, root, ctrl) end)
            pcall(function() h:K2_AttachToComponent(ctrl, FName("None"), 1, 1, 1, false) end)
            log(propName .. " pinned while armed" .. (snapped and " in rest pose" or ""))
        end
        return
    end
    pcall(sampleRest, propName, root, ctrl, still)
    if pinned[propName] then
        pinned[propName] = nil
        pcall(function() h:SetActorHiddenInGame(false) end)
        pcall(function() h:SetActorEnableCollision(true) end)
        pcall(function() h:K2_DetachFromActor(1, 1, 1) end)
        pcall(function() root:SetSimulatePhysics(true) end)
        log(propName .. " back to physics")
    end
    if not restored[propName] then
        restored[propName] = true
        local parent = nil
        pcall(function() parent = root:GetAttachParent() end)
        if valid(parent) then pcall(function() h:K2_DetachFromActor(1, 1, 1) end) end
        pcall(function() root:SetSimulatePhysics(true) end)
        log(propName .. " physics on, velocity drive")
    end
    local sim = false
    pcall(function() sim = root:IsSimulatingPhysics(FName("None")) end)
    local tl = ctrl:K2_GetComponentLocation()
    local cl = root:K2_GetComponentLocation()
    local dx, dy, dz = tl.X - cl.X, tl.Y - cl.Y, tl.Z - cl.Z
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if not sim or dist > 60 then
        root:K2_SetWorldLocation({ X = tl.X, Y = tl.Y, Z = tl.Z }, false, {}, true)
        if sim then root:SetAllPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false) end
        return
    end
    local inv = 1.0 / math.max(dt, 1.0 / 240.0)
    local vx, vy, vz = dx * inv, dy * inv, dz * inv
    local vm = math.sqrt(vx * vx + vy * vy + vz * vz)
    if not (vm == vm) then return end
    if vm > 2500 then
        local k = 2500 / vm
        vx, vy, vz = vx * k, vy * k, vz * k
    end
    root:SetAllPhysicsLinearVelocity({ X = vx, Y = vy, Z = vz }, false)
    if a and b then
        local hf = root:GetForwardVector()
        local hu = root:GetUpVector()
        local nf = toWorld(b, toLocal(a, { X = hf.X, Y = hf.Y, Z = hf.Z }))
        local nu = toWorld(b, toLocal(a, { X = hu.X, Y = hu.Y, Z = hu.Z }))
        if not valid(kml) then kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end
        local r = kml:MakeRotFromXZ(nf, nu)
        if r.Pitch == r.Pitch and r.Yaw == r.Yaw and r.Roll == r.Roll then
            root:K2_SetWorldRotation({ Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }, false, {}, true)
        end
    end
end


local function resetHands(p)
    for _, pair in ipairs({ { "GraspingHandRight", p.RightMotionController }, { "GraspingHandLeft", p.LeftMotionController } }) do
        local name, ctrl = pair[1], pair[2]
        local h = get(p, name)
        if h and valid(ctrl) then
            local root = h.RootComponent
            if valid(root) then
                pcall(function() root:SetAllPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false) end)
                pcall(function() root:SetAllPhysicsAngularVelocityInDegrees({ X = 0.0, Y = 0.0, Z = 0.0 }, false, FName("None")) end)
                local snapped = false
                pcall(function() snapped = snapToRest(name, root, ctrl) end)
                if not snapped then
                    pcall(function()
                        local l = ctrl:K2_GetComponentLocation()
                        local r = ctrl:K2_GetComponentRotation()
                        root:K2_SetWorldLocationAndRotation({ X = l.X, Y = l.Y, Z = l.Z }, { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }, false, {}, true)
                    end)
                end
                pcall(function() root:SetAllPhysicsLinearVelocity({ X = 0.0, Y = 0.0, Z = 0.0 }, false) end)
            end
        end
    end
    restCount = {}
    poseR = { loc = { X = targetR.loc.X, Y = targetR.loc.Y, Z = targetR.loc.Z }, rot = { Pitch = targetR.rot.Pitch, Yaw = targetR.rot.Yaw, Roll = targetR.rot.Roll } }
    poseL = { loc = { X = targetL.loc.X, Y = targetL.loc.Y, Z = targetL.loc.Z }, rot = { Pitch = targetL.rot.Pitch, Yaw = targetL.rot.Yaw, Roll = targetL.rot.Roll } }
    pcall(function() place(p.RightMotionController, poseR) end)
    pcall(function() place(p.LeftMotionController, poseL) end)
    log("hands reset")
end

local function keyDown(pc, name)
    local ok, v = pcall(function() return pc:IsInputKeyDown({ KeyName = FName(name) }) end)
    return ok and v == true
end

local ksl = nil
local convergeErr = false

local function converge(p, gun, fr)
    local fl = get(gun, "FireLoc")
    local fd = get(gun, "FireDirection")
    if not fl and not fd then return end
    if not valid(ksl) then ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
    if not valid(kml) then kml = StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end
    local s0 = fr.C
    local e0 = { X = s0.X + fr.F.X * 50000, Y = s0.Y + fr.F.Y * 50000, Z = s0.Z + fr.F.Z * 50000 }
    local target = e0
    local hit = {}
    local col = { R = 0, G = 0, B = 0, A = 0 }
    local ok, wasHit = pcall(function() return ksl:LineTraceSingle(p, s0, e0, 0, false, { gun }, 0, hit, true, col, col, 0.0) end)
    if ok and wasHit then
        local loc = hit.ImpactPoint or hit.Location
        if loc and loc.X then target = { X = loc.X, Y = loc.Y, Z = loc.Z } end
    end
    for _, c in ipairs({ fl, fd }) do
        if c then
            local cl = c:K2_GetComponentLocation()
            local dx, dy, dz = target.X - cl.X, target.Y - cl.Y, target.Z - cl.Z
            if dx * dx + dy * dy + dz * dz > 400 then
                local r = kml:FindLookAtRotation(cl, target)
                c:K2_SetWorldRotation({ Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }, false, {}, true)
            end
        end
    end
end

local SLOW = 0.25
local slowErr = false
local dil = 1.0
local dilSet = 1.0
local gstat = nil

local function slowmo(p, held, rdt)
    local want = held and SLOW or 1.0
    if math.abs(dil - want) < 0.002 then dil = want else dil = lerp(dil, want, math.min(1, rdt * 14)) end
    if math.abs(dil - dilSet) < 0.0005 and not (dil == 1.0 and dilSet ~= 1.0) then return end
    if not valid(gstat) then gstat = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    gstat:SetGlobalTimeDilation(p, dil)
    local selfRate = dil < 1.0 and math.min(1.0 / dil, 1.0 / SLOW) * 0.85 or 1.0
    if selfRate < 1.0 then selfRate = 1.0 end
    pcall(function() p.CustomTimeDilation = selfRate end)
    dilSet = dil
end

local LEAN = { amt = 0.0, REACH = 32.0, ROLL = 13.0, err = false, post = false }
local boardHover = nil
local mapTick = nil
local mapErr = false
local boardErr = false

local ADS_FOV_DROP = 18.0
local SET = { fov = nil, arms = "new", loaded = false }
local ads = { amt = 0.0, goal = nil, ref = nil, refFor = nil, fov = nil, fovSet = nil, err = false }
local placeHudLater = nil

local function adsRef(gun)
    if ads.refFor and same(ads.refFor, gun) then return ads.ref end
    ads.refFor = gun
    ads.ref = nil
    local mesh = (aim and same(aim.actor, gun) and aim.mesh) or meshOf(gun)
    if not mesh then return nil end
    local s = findSocket(mesh, { "Scope", "Sight", "IronSight", "RearSight", "ADS" })
    local lift = 0.6
    if not s then
        s = findSocket(mesh, { "Muzzle" })
        lift = mode == "pistol" and 3.2 or 5.0
    end
    if not s then return nil end
    ads.ref = { mesh = mesh, sock = FName(s), lift = lift }
    log("ads lines up " .. s .. " on " .. key(gun))
    return ads.ref
end

local function adsStep(p, pc, fr, dt)
    local want = 0
    if valid(pc) and valid(current) and (mode == "pistol" or mode == "rifle") and aim and same(aim.actor, current) and aim.rot and keyDown(pc, "RightMouseButton") then want = 1 end
    ads.amt = lerp(ads.amt, want, math.min(1, dt * 12))
    if math.abs(ads.amt - want) < 0.01 then ads.amt = want end
    local cam = p.VRReplicatedCamera
    if not ads.fov then
        local f = cam.FieldOfView
        if type(f) == "number" and f > 10 then ads.fov = f end
    end
    if SET.fov then ads.fov = SET.fov end
    if ads.fov then
        local f = ads.fov - ADS_FOV_DROP * ads.amt
        if not ads.fovSet or math.abs(f - ads.fovSet) > 0.05 then
            cam:SetFieldOfView(f)
            ads.fovSet = f
            if placeHudLater then pcall(placeHudLater, p) end
        end
    end
    if ads.amt <= 0 or not valid(current) or not aim or not same(aim.actor, current) or not aim.rot then
        ads.goal = nil
        return
    end
    local r = adsRef(current)
    if not r then return end
    if want == 1 then
        local w = r.mesh:GetSocketLocation(r.sock)
        local l = toLocal(fr, { X = w.X - fr.C.X, Y = w.Y - fr.C.Y, Z = w.Z - fr.C.Z })
        ads.goal = { X = aim.base.loc.X - (mode == "pistol" and 14.0 or 8.0), Y = poseR.loc.Y - l.Y, Z = poseR.loc.Z - r.lift - l.Z }
    end
    if ads.goal then
        local b = aim.base.loc
        targetR = { loc = { X = lerp(b.X, ads.goal.X, ads.amt), Y = lerp(b.Y, ads.goal.Y, ads.amt), Z = lerp(b.Z, ads.goal.Z, ads.amt) }, rot = aim.rot }
    end
end

local RIG = (function()
    local R = { owned = {}, mag = {}, comp = nil, holder = nil, state = nil, busyUntil = 0.0, clock = 0.0, anims = {}, lens = {}, failed = false, err = false, off = nil, gun = nil, goal = nil, base = nil }
    local IDT = { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Translation = { X = 0.0, Y = 0.0, Z = 0.0 }, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
    local ROT = { Pitch = 0.0, Yaw = -90.0, Roll = 0.0 }
    local SC = 100.0
    local ANIMS = { idle = "A_Pistol_Idle", walk = "A_Pistol_Walk", fire = "A_Pistol_Fire", fire2 = "A_Pistol_Fire2", fire3 = "A_Pistol_Fire3", reload = "A_Pistol_ReloadFull" }
    local FIRES = { "fire", "fire2", "fire3" }

    local API = {}
    local AIM = { dist = 21.0, drop = -0.15 }
    local SIGHT = { { X = -0.0028, Y = 0.1642, Z = -0.0574 }, { X = -0.0024, Y = 0.2095, Z = 0.0958 } }

    local function rd(o, n)
        local ok, v = pcall(function() return o[n] end)
        if ok and type(v) == "number" then return v end
        return nil
    end

    local function readAmmo(g)
        if not valid(g) then return nil, nil end
        local mx = rd(g, "AmmoMAX")
        if mx and mx <= 0 then mx = nil end
        return rd(g, "Ammo"), mx
    end

    local function letFire(g, on)
        if g and valid(g) then pcall(function() g.CanBeFired = on end) end
    end

    local function qrot(q, v)
        local tx = 2 * (q.Y * v.Z - q.Z * v.Y)
        local ty = 2 * (q.Z * v.X - q.X * v.Z)
        local tz = 2 * (q.X * v.Y - q.Y * v.X)
        return { X = v.X + q.W * tx + (q.Y * tz - q.Z * ty), Y = v.Y + q.W * ty + (q.Z * tx - q.X * tz), Z = v.Z + q.W * tz + (q.X * ty - q.Y * tx) }
    end

    local function rotv(r, v)
        local pp, yy, rr = math.rad(r.Pitch), math.rad(r.Yaw), math.rad(r.Roll)
        local SP, CP, SY, CY, SR, CR = math.sin(pp), math.cos(pp), math.sin(yy), math.cos(yy), math.sin(rr), math.cos(rr)
        local ax = { CP * CY, CP * SY, SP }
        local ay = { SR * SP * CY - CR * SY, SR * SP * SY + CR * CY, -SR * CP }
        local az = { -(CR * SP * CY + SR * SY), CY * SR - CR * SP * SY, CR * CP }
        return { X = v.X * ax[1] + v.Y * ay[1] + v.Z * az[1], Y = v.X * ax[2] + v.Y * ay[2] + v.Z * az[2], Z = v.X * ax[3] + v.Y * ay[3] + v.Z * az[3] }
    end

    local function sightsAt(t, flip)
        local out = {}
        for i, sp in ipairs(SIGHT) do
            local r = qrot(t.Rotation, { X = sp.X, Y = sp.Y * flip, Z = sp.Z })
            out[i] = { X = t.Translation.X + r.X, Y = t.Translation.Y + r.Y, Z = t.Translation.Z + r.Z }
        end
        return out[1], out[2]
    end

    local function sights()
        local sc = valid(R.vis) and R.vis or R.comp
        local ok, t = pcall(function() return sc:GetSocketTransform(FName("PBody"), 2) end)
        if not ok or not t or not t.Translation or not t.Rotation then return nil end
        if not R.flip then
            local a1 = sightsAt(t, 1)
            local a2 = sightsAt(t, -1)
            R.flip = (a1.Z >= a2.Z) and 1 or -1
            local r, f = sightsAt(t, R.flip)
            log(string.format("rig sights flip %d rear %.1f %.1f %.1f front %.1f %.1f %.1f", R.flip, r.X * SC, r.Y * SC, r.Z * SC, f.X * SC, f.Y * SC, f.Z * SC))
        end
        return sightsAt(t, R.flip)
    end

    local function aimPose(rear, front)
        local d = { X = (front.X - rear.X) * SC, Y = (front.Y - rear.Y) * SC, Z = (front.Z - rear.Z) * SC }
        local yaw, roll = ROT.Yaw, ROT.Roll
        local function pitchAt(y, r)
            local c = rotv({ Pitch = 0.0, Yaw = y, Roll = r }, d)
            return math.deg(math.atan(c.Z, math.sqrt(c.X * c.X + c.Y * c.Y)))
        end
        for _ = 1, 5 do
            local b = rotv({ Pitch = 0.0, Yaw = yaw, Roll = roll }, d)
            yaw = yaw - math.deg(math.atan(b.Y, b.X))
            local f0 = pitchAt(yaw, roll)
            local sl = (pitchAt(yaw, roll + 0.5) - f0) / 0.5
            if math.abs(sl) > 1e-4 then roll = roll - f0 / sl end
        end
        yaw = math.max(ROT.Yaw - 25.0, math.min(ROT.Yaw + 25.0, yaw))
        roll = math.max(-25.0, math.min(25.0, roll))
        local rot = { Pitch = 0.0, Yaw = yaw, Roll = roll }
        local rc = rotv(rot, { X = rear.X * SC, Y = rear.Y * SC, Z = rear.Z * SC })
        return rot, { X = AIM.dist - rc.X, Y = -rc.Y, Z = AIM.drop - rc.Z }
    end

    local arh = nil
    local function load(path)
        local o = StaticFindObject(path)
        if valid(o) then return o end
        if not valid(arh) then arh = StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers") end
        if valid(arh) then
            local ok, r = pcall(function()
                local n = nil
                pcall(function() n = FName(path, EFindName.FNAME_Add) end)
                if not n then n = FName(path) end
                return arh:GetAsset({ ObjectPath = n })
            end)
            if ok and valid(r) then return r end
            if not ok and not R.loadErr then R.loadErr = true log("rig load error: " .. tostring(r)) end
        end
        pcall(function() LoadAsset(path) end)
        o = StaticFindObject(path)
        if valid(o) then return o end
        return nil
    end

    local function clearOld()
        for _, c in ipairs(FindAllOf("SkeletalMeshComponent") or {}) do
            if valid(c) and not same(c, R.comp) then
                local m = nil
                pcall(function() m = c.SkeletalMesh end)
                if valid(m) and m:GetFName():ToString() == "SK_PistolArms" then
                    local o = nil
                    pcall(function() o = c:GetOwner() end)
                    if valid(o) then pcall(function() o:K2_DestroyActor() end) end
                end
            end
        end
    end

    local function build(p)
        log("rig: loading mesh")
        local mesh = load("/Game/FlatRig/SK_PistolArms.SK_PistolArms")
        if not mesh then
            R.failed = true
            log("pistol rig not found, is BTVR-FlatRig_P.pak in the Paks folder?")
            return false
        end
        log("rig: mesh loaded, clearing old")
        clearOld()
        log("rig: loading anims")
        for k, n in pairs(ANIMS) do
            R.anims[k] = load("/Game/FlatRig/" .. n .. "." .. n)
            if R.anims[k] then
                local ok, l = pcall(function() return R.anims[k]:GetPlayLength() end)
                R.lens[k] = (ok and type(l) == "number" and l > 0) and l or 0.5
            end
        end
        log("rig: spawning")
        local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local a = gs:BeginDeferredActorSpawnFromClass(p, StaticFindObject("/Script/Engine.Actor"), IDT, 1, nil)
        a = gs:FinishSpawningActor(a, IDT)
        local root = a:AddComponentByClass(StaticFindObject("/Script/Engine.SceneComponent"), false, IDT, false)
        a:K2_AttachToComponent(p.VRReplicatedCamera, FName("None"), 0, 0, 0, false)
        pcall(function() root:SetRelativeScale3D({ X = SC, Y = SC, Z = SC }) end)
        local base = load("/Game/AbandonedRoom/Materials/Master_Material/M_MasterMaterial.M_MasterMaterial")
        if not base then
            load("/Game/AbandonedRoom/Materials/M_Bed.M_Bed")
            base = StaticFindObject("/Game/AbandonedRoom/Materials/Master_Material/M_MasterMaterial.M_MasterMaterial")
        end
        local skc = StaticFindObject("/Script/Engine.SkeletalMeshComponent")
        local mids = nil
        R.comps, R.vis = {}, nil
        for k, an in pairs(R.anims) do
            local c = a:AddComponentByClass(skc, false, IDT, false)
            pcall(function() c.VisibilityBasedAnimTickOption = 0 end)
            pcall(function() c.bEnableUpdateRateOptimizations = false end)
            pcall(function() c.AnimationMode = 1 end)
            local okData = pcall(function() c.AnimationData = { AnimToPlay = an, bSavedLooping = true, bSavedPlaying = true, SavedPosition = 0.0, SavedPlayRate = 1.0 } end)
            c:SetSkeletalMesh(mesh, true)
            if not okData then pcall(function() c:PlayAnimation(an, true) end) end
            pcall(function() c:SetCastShadow(false) end)
            pcall(function() c:SetCollisionEnabled(0) end)
            pcall(function() c:SetBoundsScale(4.0) end)
            pcall(function() c:SetVisibility(false, false) end)
            if valid(base) then
                if not mids then
                    mids = {}
                    for i, set in ipairs({ { "T_Arms_C", "T_Arms_N", "T_Arms_ORM" }, { "T_Pistol_C", "T_Pistol_N", "T_Pistol_ORM" } }) do
                        local ok, mid = pcall(function() return c:CreateDynamicMaterialInstance(i - 1, base, FName("None")) end)
                        if ok and valid(mid) then
                            mids[i] = mid
                            for j, prm in ipairs({ "Albedo", "Normal", "RMA" }) do
                                local t = load("/Game/FlatRig/Tex/" .. set[j] .. "." .. set[j])
                                if t then pcall(function() mid:SetTextureParameterValue(FName(prm), t) end) end
                            end
                        end
                    end
                else
                    for i, mid in pairs(mids) do pcall(function() c:SetMaterial(i - 1, mid) end) end
                end
            end
            R.comps[k] = c
        end
        if not valid(base) then log("rig material missing, arms will be gray") end
        local c = R.comps.idle
        if not valid(c) then
            R.failed = true
            log("pistol rig has no idle animation")
            return false
        end
        R.comp, R.holder, R.state, R.off = c, a, nil, nil
        log("pistol rig built")
        return true
    end

    local ONESHOT = { fire = true, fire2 = true, fire3 = true, reload = true }

    local function play(k)
        local c = R.comps and R.comps[k]
        if not valid(c) then return end
        if R.vis ~= c then
            pcall(function() c:SetVisibility(true, false) end)
            if valid(R.vis) then pcall(function() R.vis:SetVisibility(false, false) end) end
            R.vis = c
        end
        if ONESHOT[k] then pcall(function() c:SetPosition(0.0, false) end) end
        R.state = k
    end

    local function calibrate()
        local ok, t = pcall(function() return R.comp:GetSocketTransform(FName("Head_Cam"), 2) end)
        local h = ok and t and t.Translation
        if h and h.X then
            R.off = { X = -h.Y * SC, Y = h.X * SC, Z = -h.Z * SC }
            log(string.format("rig camera bone %.1f %.1f %.1f", h.X * SC, h.Y * SC, h.Z * SC))
        else
            R.off = { X = -2.0, Y = 0.0, Z = -6.0 }
            log("rig has no Head_Cam bone, using a guess")
        end
    end

    local function show(on)
        if not valid(R.holder) then return end
        pcall(function() R.holder:SetActorHiddenInGame(not on) end)
    end

    local function keepTicking(a)
        for _, c in ipairs(componentsOf(a)) do
            if className(c):find("SkeletalMesh") then
                pcall(function() c.VisibilityBasedAnimTickOption = 0 end)
            end
        end
    end

    local function hideGun(g)
        local prev = R.gun
        if R.gun and not same(R.gun, g) and valid(R.gun) then pcall(function() R.gun:SetActorHiddenInGame(false) end) end
        R.gun = g
        if g and valid(g) then
            pcall(keepTicking, g)
            pcall(function() g:SetActorHiddenInGame(true) end)
        end
        for _, m in ipairs(FindAllOf("BP_SkeletalMag_C") or {}) do
            if valid(m) then
                local par = nil
                pcall(function() par = m:GetAttachParentActor() end)
                if valid(par) and prev and same(par, prev) and not same(prev, g) then pcall(function() m:SetActorHiddenInGame(false) end) end
                if valid(par) and g and same(par, g) then
                    pcall(keepTicking, m)
                    pcall(function() m:SetActorHiddenInGame(true) end)
                end
            end
        end
    end

    local function justPressed(pc, k)
        local ok, v = pcall(function() return pc:WasInputKeyJustPressed({ KeyName = FName(k) }) end)
        return ok and v == true
    end

    local function step(p, pc, fr, dt, spd)
        R.clock = R.clock + dt
        local isPistol = valid(current) and mode == "pistol" and SET.arms ~= "classic"
        if not isPistol then
            if R.reloadAt and R.gun then R.mag[key(R.gun)] = nil end
            letFire(R.gun, true)
            R.reloadAt, R.blocked = nil, nil
            if R.gun then hideGun(nil) end
            if valid(R.holder) then show(false) end
            R.state = nil
            return
        end
        if R.failed then return end
        if not valid(R.holder) or not valid(R.comp) then
            if not build(p) then return end
        end
        if not same(R.gun, current) then
            if R.reloadAt and R.gun then R.mag[key(R.gun)] = nil end
            letFire(R.gun, true)
            hideGun(current)
            R.owned[key(current)] = true
            R.state, R.reloadAt, R.aim, R.blocked = nil, nil, nil, nil
        end
        show(true)
        if not R.state then play("idle", true) return end
        if not R.off then calibrate() end
        local busy = R.clock < R.busyUntil
        local g = current
        local k = key(g)
        local ammo, full = readAmmo(g)
        full = full or 15
        if R.mag[k] == nil then R.mag[k] = full end
        if ammo and ammo < full then
            if API.refill then pcall(API.refill, g) end
            if not R.reloadAt then
                R.mag[k] = math.max(0, R.mag[k] - (full - ammo))
                local f = FIRES[math.random(1, #FIRES)]
                play(f, false)
                R.busyUntil = R.clock + (R.lens[f] or 0.25)
            end
        end
        if R.reloadAt and R.clock >= R.reloadAt then
            R.reloadAt = nil
            R.mag[k] = full
        end
        local function reload()
            if R.reloadAt or R.mag[k] >= full then return end
            play("reload", false)
            local len = R.lens.reload or 1.6
            R.busyUntil = R.clock + len
            R.reloadAt = R.clock + len * 0.85
        end
        if valid(pc) then
            if justPressed(pc, "R") and not keyDown(pc, "LeftControl") then
                reload()
            elseif justPressed(pc, "LeftMouseButton") and R.mag[k] <= 0 then
                reload()
            end
        end
        local block = R.mag[k] <= 0 or R.reloadAt ~= nil
        if block then
            letFire(g, false)
            R.blocked = true
            R.offSince = nil
        elseif R.blocked then
            letFire(g, true)
            R.blocked = nil
        else
            local ok, cf = pcall(function() return g.CanBeFired end)
            if ok and cf == false then
                R.offSince = R.offSince or R.clock
                if R.clock - R.offSince > 0.25 then
                    letFire(g, true)
                    R.offSince = nil
                end
            else
                R.offSince = nil
            end
        end
        busy = R.clock < R.busyUntil
        if not busy then
            local want = spd > 40 and "walk" or "idle"
            if R.state ~= want then play(want, true) end
        end
        local o = R.off or { X = 0.0, Y = 0.0, Z = 0.0 }
        local loc = { X = o.X, Y = o.Y, Z = o.Z }
        local rot = { Pitch = ROT.Pitch, Yaw = ROT.Yaw, Roll = ROT.Roll }
        if ads.amt > 0 then
            if not R.aim or not busy then
                local rear, front = sights()
                if rear then
                    local ar, al = aimPose(rear, front)
                    R.aim = { rot = ar, loc = al }
                end
            end
            if R.aim then
                local t = ads.amt
                loc = { X = lerp(o.X, R.aim.loc.X, t), Y = lerp(o.Y, R.aim.loc.Y, t), Z = lerp(o.Z, R.aim.loc.Z, t) }
                rot = { Pitch = 0.0, Yaw = lerp(ROT.Yaw, R.aim.rot.Yaw, t), Roll = lerp(ROT.Roll, R.aim.rot.Roll, t) }
            end
        else
            R.aim = nil
        end
        pcall(function() R.holder.RootComponent:K2_SetRelativeLocationAndRotation(loc, rot, false, {}, true) end)
    end

    API.owns = function(g)
        return SET.arms ~= "classic" and g ~= nil and valid(g) and R.owned[key(g)] == true
    end

    API.step = function(p, pc, fr, dt, spd)
        local ok, e = pcall(step, p, pc, fr, dt, spd)
        if not ok and not R.err then R.err = true log("pistol rig failed: " .. tostring(e)) end
    end

    return API
end)()

local function tick(p, dt)
    if dt <= 0 or dt > 0.25 then dt = 0.016 end
    local pc = p:GetController()
    local sprint, crouchHeld = false, false
    if valid(pc) then
        sprint = keyDown(pc, "LeftShift")
        crouchHeld = keyDown(pc, "LeftControl")
    end
    local spaceHeld = valid(pc) and keyDown(pc, "SpaceBar")
    local realDt = dt
    pcall(function() local cd = p.CustomTimeDilation if type(cd) == "number" and cd > 0 and dil < 1 then realDt = dt / (dil * cd) end end)
    if realDt > 0.1 then realDt = 0.016 end
    local okS, eS = pcall(slowmo, p, spaceHeld, realDt)
    if not okS and not slowErr then slowErr = true log("slowmo failed: " .. tostring(eS)) end
    if mapTick then
        local okM, eM = pcall(mapTick, p, pc)
        if not okM and not mapErr then mapErr = true log("map menu failed: " .. tostring(eM)) end
    end
    if boardHover then
        local okB, eB = pcall(boardHover, p, realDt)
        if not okB and not boardErr then boardErr = true log("board failed: " .. tostring(eB)) end
    end
    local crouch = crouchHeld or crouchToggle
    if crouch then sprint = false end

    local mc = get(p, "VRMovementReference") or get(p, "CharacterMovement")
    local vel = p:GetVelocity()
    local spd = math.sqrt(vel.X * vel.X + vel.Y * vel.Y)
    if mc then
        local want = (crouch and SPEED_CROUCH or (sprint and SPEED_SPRINT or SPEED_WALK)) * (1.0 - 0.4 * ads.amt)
        speed = lerp(speed, want, math.min(1, dt * 5))
        mc.MaxWalkSpeed = speed
        mc.MaxAcceleration = 1350.0
        mc.BrakingDecelerationWalking = 1250.0
        mc.GroundFriction = 7.0
    end

    eye = lerp(eye, crouch and EYE_CROUCH or EYE_STAND, math.min(1, dt * 9))
    local moving = math.min(1, spd / 300)
    bobAmt = lerp(bobAmt, moving, math.min(1, dt * 6))
    bobT = bobT + dt * (sprint and 13.0 or (crouch and 7.0 or 9.5)) * math.max(0.2, moving)
    local amp = (sprint and 1.6 or 0.9) * (1.0 - 0.85 * ads.amt)
    local bz = math.sin(bobT * 2) * amp * bobAmt
    local by = math.cos(bobT) * amp * 0.6 * bobAmt

    local leanWant = 0
    if valid(pc) then
        if keyDown(pc, "Q") then leanWant = leanWant - 1 end
        if keyDown(pc, "E") then leanWant = leanWant + 1 end
    end
    LEAN.amt = lerp(LEAN.amt, leanWant, math.min(1, realDt * 10))
    if math.abs(LEAN.amt) < 0.002 then LEAN.amt = 0 end
    local cam = p.VRReplicatedCamera
    cam:K2_SetRelativeLocation({ X = 0.0, Y = by, Z = eye + bz - math.abs(LEAN.amt) * 5.0 }, false, {}, true)
    if LEAN.amt ~= 0 then
        local okL2, eL2 = pcall(function()
            local base = cam:K2_GetComponentLocation()
            local r = cam:GetRightVector()
            local hl = math.sqrt(r.X * r.X + r.Y * r.Y)
            if hl < 0.01 then return end
            local rx, ry = r.X / hl, r.Y / hl
            local side = LEAN.amt < 0 and -1 or 1
            local reach = LEAN.REACH
            if not valid(ksl) then ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
            local hit = {}
            local col = { R = 0, G = 0, B = 0, A = 0 }
            local ign = { p }
            if valid(current) then ign[2] = current end
            local e = { X = base.X + rx * side * (reach + 12), Y = base.Y + ry * side * (reach + 12), Z = base.Z }
            local ok, wasHit = pcall(function() return ksl:LineTraceSingle(p, base, e, 0, false, ign, 0, hit, true, col, col, 0.0) end)
            if ok and wasHit and type(hit.Distance) == "number" then reach = math.max(0, math.min(reach, hit.Distance - 12)) end
            local off = reach * math.abs(LEAN.amt) * side
            cam:K2_SetWorldLocation({ X = base.X + rx * off, Y = base.Y + ry * off, Z = base.Z }, false, {}, true)
        end)
        if not okL2 and not LEAN.err then LEAN.err = true log("lean failed: " .. tostring(eL2)) end
    end

    local fr = camFrame(cam)
    local pa = prevCam
    prevCam = fr
    local still = false
    if pa then
        local turn = math.abs(dot(fr.F, pa.F) - 1) + math.abs(dot(fr.U, pa.U) - 1)
        still = turn < 1e-6 and spd < 5
    end
    if aim and valid(aim.actor) and same(current, aim.actor) and not leftLocked and aim.rot then
        targetR = { loc = aim.base.loc, rot = aim.rot }
    end
    local okA, eA = pcall(adsStep, p, pc, fr, dt)
    if not okA and not ads.err then ads.err = true log("ads failed: " .. tostring(eA)) end
    RIG.step(p, pc, fr, dt, spd)

    if valid(current) then
        local okC, eC = xpcall(converge, debug.traceback, p, current, fr)
        if not okC and not convergeErr then convergeErr = true log("aim converge failed: " .. tostring(eC):gsub("\n", " | ")) end
    end

    local armedNow = true
    if armedNow ~= watchHidden then
        local w = get(p, "WatchRef")
        if w then
            local ok = pcall(function() w:SetActorHiddenInGame(armedNow) end)
            if ok then watchHidden = armedNow end
        end
    end

    local okL, eL = pcall(driveHand, p, "GraspingHandRight", p.RightMotionController, dt, pa, fr, true, still)
    if not okL and not lockLog.errR then lockLog.errR = true log("drive right failed: " .. tostring(eL)) end
    local okR, eR = pcall(driveHand, p, "GraspingHandLeft", p.LeftMotionController, dt, pa, fr, true, still)
    if not okR and not lockLog.errL then lockLog.errL = true log("drive left failed: " .. tostring(eR)) end

    local t = math.min(1, dt * 14)
    blend(poseR, targetR, t)
    place(p.RightMotionController, poseR)
    if not leftLocked then
        blend(poseL, targetL, t)
        place(p.LeftMotionController, poseL)
    end
end

local function hookTick()
    if hooked then return end
    local ok, err = pcall(function()
        RegisterHook("/Game/VRExpansion/Vive/FPS_VivePawnCharacter.FPS_VivePawnCharacter_C:ReceiveTick", function(self, dt)
            local p = self:get()
            local d = dt:get()
            local ok2, e2 = pcall(tick, p, d)
            if not ok2 then
                if not hooked_err then hooked_err = true log("tick error: " .. tostring(e2)) end
            end
        end, function(self, dt)
            if LEAN.amt == 0 and not LEAN.post then return end
            LEAN.post = LEAN.amt ~= 0
            pcall(function()
                local cam = self:get().VRReplicatedCamera
                local r = cam:K2_GetComponentRotation()
                cam:K2_SetWorldRotation({ Pitch = r.Pitch, Yaw = r.Yaw, Roll = LEAN.amt * LEAN.ROLL }, false, {}, true)
            end)
        end)
    end)
    hooked = ok
    log("tick hook " .. (ok and "on" or ("failed: " .. tostring(err))))
end

local function mapping(action, keyName)
    return { ActionName = FName(action), bShift = false, bCtrl = false, bAlt = false, bCmd = false, Key = { KeyName = FName(keyName) } }
end

local remapped = false

local function remapFire()
    if remapped then return end
    local is = StaticFindObject("/Script/Engine.Default__InputSettings")
    if not valid(is) then return end
    pcall(function() is:RemoveActionMapping(mapping("TriggerRight", "RightMouseButton"), false) end)
    pcall(function() is:RemoveActionMapping(mapping("TriggerLeft", "LeftMouseButton"), false) end)
    pcall(function() is:RemoveActionMapping(mapping("TriggerRight", "LeftMouseButton"), false) end)
    pcall(function() is:RemoveActionMapping(mapping("GripLeft", "Q"), false) end)
    pcall(function() is:RemoveActionMapping(mapping("GripRight", "E"), false) end)
    local ok, err = pcall(function() is:AddActionMapping(mapping("TriggerRight", "LeftMouseButton"), true) end)
    pcall(function() is:ForceRebuildKeymaps() end)
    remapped = ok
    log("fire on left click " .. (ok and "set" or ("failed: " .. tostring(err))))
end

local ammoLogged = {}

local function num(o, n)
    local ok, v = pcall(function() return o[n] end)
    if ok and type(v) == "number" then return v end
    return nil
end

local function topUp(gun)
    if not valid(gun) then return end
    local k = key(gun)
    if not ammoLogged[k] then
        ammoLogged[k] = true
        log("ammo " .. k .. " Ammo=" .. tostring(num(gun, "Ammo")) .. " AmmoMAX=" .. tostring(num(gun, "AmmoMAX")) .. " magazineAmmo=" .. tostring(num(gun, "magazineAmmo")) .. " internal=" .. tostring(gun.bUseInternalMag) .. " chamber=" .. tostring(gun.chamberround))
    end
    local mx = num(gun, "AmmoMAX")
    if not mx or mx <= 0 then mx = 30 end
    local a = num(gun, "Ammo")
    if a and a < mx then pcall(function() gun.Ammo = mx end) end
    local ma = num(gun, "magazineAmmo")
    if ma and ma < mx then pcall(function() gun.magazineAmmo = mx end) end
    pcall(function() if gun.chamberround == false then gun.chamberround = true end end)
    local mags = FindAllOf("BP_SkeletalMag_C")
    if mags then
        for _, m in ipairs(mags) do
            if valid(m) then
                local parent = nil
                pcall(function() parent = m:GetAttachParentActor() end)
                if same(parent, gun) then
                    local mm = num(m, "MaxAmmo") or mx
                    local cur = num(m, "magazineAmmo")
                    if cur and cur < mm then pcall(function() m.magazineAmmo = mm end) end
                end
            end
        end
    end
end

RIG.refill = topUp

local hud = {}

local function spawnText(p, text, size, color, halign, valign)
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local cls = StaticFindObject("/Script/Engine.TextRenderActor")
    local t = { Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Translation = { X = 0.0, Y = 0.0, Z = 0.0 }, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
    local a = gs:BeginDeferredActorSpawnFromClass(p, cls, t, 1, nil)
    a = gs:FinishSpawningActor(a, t)
    local tr = a.TextRender
    tr:K2_SetText(FText(text))
    tr:SetWorldSize(size)
    tr:SetHorizontalAlignment(halign)
    tr:SetVerticalAlignment(valign)
    tr:SetTextRenderColor(color)
    pcall(function() tr:SetCastShadow(false) end)
    pcall(function() a:SetActorEnableCollision(false) end)
    a:K2_AttachToComponent(p.VRReplicatedCamera, FName("None"), 2, 2, 1, false)
    return a
end

local function placeHud(p)
    local cam = p.VRReplicatedCamera
    local fov = 90.0
    pcall(function() local f = cam.FieldOfView if type(f) == "number" and f > 10 then fov = f end end)
    local d = 12.0
    local hw = d * math.tan(math.rad(fov * 0.5))
    local hh = hw * 9.0 / 16.0
    local face = { Pitch = 0.0, Yaw = 180.0, Roll = 0.0 }
    if valid(hud.dot) then hud.dot.RootComponent:K2_SetRelativeLocationAndRotation({ X = d, Y = 0.0, Z = 0.0 }, face, false, {}, true) end
    if valid(hud.tag) then hud.tag.RootComponent:K2_SetRelativeLocationAndRotation({ X = d, Y = -hw * 0.95, Z = -hh * 0.93 }, face, false, {}, true) end
end

placeHudLater = placeHud

local hudCleaned = false
local firstReset = false

local function cleanOldHud(p)
    local list = FindAllOf("TextRenderActor")
    local n = 0
    if list then
        for _, a in ipairs(list) do
            if valid(a) then
                local parent = nil
                pcall(function() parent = a:GetAttachParentActor() end)
                if same(parent, p) then
                    pcall(function() a:K2_DestroyActor() end)
                    n = n + 1
                end
            end
        end
    end
    if n > 0 then log("cleared " .. n .. " old hud pieces") end
end

local function ensureHud(p)
    if not hudCleaned then
        hudCleaned = true
        pcall(cleanOldHud, p)
    end
    local fresh = false
    if not valid(hud.dot) then
        local ok, a = pcall(spawnText, p, "\u{2022}", 0.27, { R = 64, G = 64, B = 64, A = 255 }, 1, 2)
        if ok then hud.dot = a fresh = true else log("crosshair failed: " .. tostring(a)) end
    end
    if not valid(hud.tag) then
        local ok, a = pcall(spawnText, p, "flat-screen-bloodtrail-1.1.0", 0.16, { R = 210, G = 210, B = 210, A = 255 }, 0, 3)
        if ok then hud.tag = a fresh = true else log("version text failed: " .. tostring(a)) end
    end
    if fresh then pcall(placeHud, p) log("hud placed") end
end

local BOARD = {
    Level_Trigger_PaintThinner = { "paint thinner", "BndEvt__Level_Trigger_APT_K2Node_ActorBoundEvent_1_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Compound = { "heartbreaker", "BndEvt__Level_Trigger_Compound_K2Node_ActorBoundEvent_13_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Jumper = { "jumper", "BndEvt__Level_Trigger_FOREST_K2Node_ActorBoundEvent_49_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_BELIEVER = { "believer", "BndEvt__Level_Trigger_BELIEVER_K2Node_ActorBoundEvent_24_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_HOMEWRECKER = { "homewrecker", "BndEvt__Level_Trigger_HOMEWRECKER_K2Node_ActorBoundEvent_27_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Dreamcatcher = { "dreamcatcher", "BndEvt__Map_Beta_Basement_Level_Trigger_Dreamcatcher_K2Node_ActorBoundEvent_32_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_WhiteNoise = { "white noise", "BndEvt__Level_Trigger_SANDBOX_K2Node_ActorBoundEvent_5_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_BlackSite = { "black site", "BndEvt__Map_Beta_Basement_Level_Trigger_NewSANDBOX_K2Node_ActorBoundEvent_5_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_ColdRoller = { "cold roller", "BndEvt__Map_Beta_Basement_Level_Trigger_NewSANDBOX2_K2Node_ActorBoundEvent_28_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_GrayMatter = { "gray matter", "BndEvt__Map_Beta_Basement_Level_Trigger_FY_K2Node_ActorBoundEvent_31_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Doppelganger = { "doppelganger", "BndEvt__Map_Beta_Basement_Level_Trigger_DOPPEL_K2Node_ActorBoundEvent_30_ActorBeginOverlapSignature__DelegateSignature" },
    Trigger_ArcadeStart = { "start", "BndEvt__Trigger_ArcadeStart_K2Node_ActorBoundEvent_166_ActorBeginOverlapSignature__DelegateSignature" },
    TriggerVolume_quit = { "quit", "BndEvt__TriggerVolume_1_K2Node_ActorBoundEvent_2_ActorBeginOverlapSignature__DelegateSignature" },
    RaidStartTriggerBox = { "start raid", "BndEvt__RaidStartTriggerBox_K2Node_ActorBoundEvent_18_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_1 = { "raid 1", "BndEvt__Level_Trigger_Raid_Lvl_1_K2Node_ActorBoundEvent_6_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_2 = { "raid 2", "BndEvt__Level_Trigger_Raid_Lvl_2_K2Node_ActorBoundEvent_7_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_3 = { "raid 3", "BndEvt__Level_Trigger_Raid_Lvl_3_K2Node_ActorBoundEvent_9_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_4 = { "raid 4", "BndEvt__Level_Trigger_Raid_Lvl_4_K2Node_ActorBoundEvent_10_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_5 = { "raid 5", "BndEvt__Level_Trigger_Raid_Lvl_5_K2Node_ActorBoundEvent_11_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_6 = { "raid 6", "BndEvt__Level_Trigger_Raid_Lvl_6_K2Node_ActorBoundEvent_12_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_7 = { "raid 7", "BndEvt__Level_Trigger_Raid_Lvl_7_K2Node_ActorBoundEvent_14_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_8 = { "raid 8", "BndEvt__Level_Trigger_Raid_Lvl_8_K2Node_ActorBoundEvent_15_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_9 = { "raid 9", "BndEvt__Level_Trigger_Raid_Lvl_9_K2Node_ActorBoundEvent_16_ActorBeginOverlapSignature__DelegateSignature" },
    Level_Trigger_Raid_Lvl_10 = { "raid 10", "BndEvt__Level_Trigger_Raid_Lvl_10_K2Node_ActorBoundEvent_17_ActorBeginOverlapSignature__DelegateSignature" },
    Trigger_BasicInstructions = { "basics", "BndEvt__Trigger_BasicInstructions_K2Node_ActorBoundEvent_3_ActorBeginOverlapSignature__DelegateSignature" },
    Trigger_BasicInstructions2 = { "weapons", "BndEvt__Trigger_BasicInstructions2_K2Node_ActorBoundEvent_25_ActorBeginOverlapSignature__DelegateSignature" },
    Trigger_BasicInstructions3 = { "melee", "BndEvt__Trigger_BasicInstructions3_K2Node_ActorBoundEvent_26_ActorBeginOverlapSignature__DelegateSignature" },
    Trigger_BasicInstructions4 = { "crack", "BndEvt__Trigger_BasicInstructions4_K2Node_ActorBoundEvent_38_ActorBeginOverlapSignature__DelegateSignature" },
    Trigger_BasicInstructions5 = { "advanced", "BndEvt__Trigger_BasicInstructions5_K2Node_ActorBoundEvent_52_ActorBeginOverlapSignature__DelegateSignature" },
}

local COMP_MENUS = {
    BP_DugVrMenu_C = {
        { "Box6rbutton", "right holster >", "BndEvt__Box6_K2Node_ComponentBoundEvent_7_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Box1lbutton", "< right holster", "BndEvt__Box1_K2Node_ComponentBoundEvent_6_ComponentBeginOverlapSignature__DelegateSignature" },
        { "backrightbutton", "back holster >", "BndEvt__Box5_K2Node_ComponentBoundEvent_5_ComponentBeginOverlapSignature__DelegateSignature" },
        { "backleftbutton", "< back holster", "BndEvt__Box2_K2Node_ComponentBoundEvent_4_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Box4rbutton", "left holster >", "BndEvt__Box4_K2Node_ComponentBoundEvent_3_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Box3lbutton", "< left holster", "BndEvt__Box3_K2Node_ComponentBoundEvent_2_ComponentBeginOverlapSignature__DelegateSignature" },
    },
    BP_DugVrRndOption_C = {
        { "NonMovinButton", "non-moving enemies", "BndEvt__BP_DugVrRndOption_NonMovinButton_K2Node_ComponentBoundEvent_5_ComponentBeginOverlapSignature__DelegateSignature" },
        { "InnocentVictimsbutton", "innocent victims", "BndEvt__BP_DugVrRndOption_InnocentVictimsbutton_K2Node_ComponentBoundEvent_3_ComponentBeginOverlapSignature__DelegateSignature" },
        { "wavebuttonplus", "waves +", "BndEvt__wavebuttonplus_K2Node_ComponentBoundEvent_17_ComponentBeginOverlapSignature__DelegateSignature" },
        { "WaveButtonminus", "waves -", "BndEvt__WaveButtonminus_K2Node_ComponentBoundEvent_16_ComponentBeginOverlapSignature__DelegateSignature" },
        { "BOXERSbutton", "boxers", "BndEvt__bOXERSbutton_K2Node_ComponentBoundEvent_15_ComponentBeginOverlapSignature__DelegateSignature" },
        { "SLASHERSersbutton", "slashers", "BndEvt__SLASHERSersbutton_K2Node_ComponentBoundEvent_14_ComponentBeginOverlapSignature__DelegateSignature" },
        { "ShootersButton", "shooters", "BndEvt__Shootersbutton_K2Node_ComponentBoundEvent_13_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Brutalbutton", "brutal", "BndEvt__Brutalbutton_K2Node_ComponentBoundEvent_12_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Hardbutton", "hard", "BndEvt__Hardbutton_K2Node_ComponentBoundEvent_11_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Easybutton", "easy", "BndEvt__Easybutton_K2Node_ComponentBoundEvent_9_ComponentBeginOverlapSignature__DelegateSignature" },
        { "Normalbutton", "normal", "BndEvt__Normalbutton_K2Node_ComponentBoundEvent_7_ComponentBeginOverlapSignature__DelegateSignature" },
        { "poolplusbutton", "enemy pool +", "BndEvt__Box6_K2Node_ComponentBoundEvent_7_ComponentBeginOverlapSignature__DelegateSignature" },
        { "poolminusbutton", "enemy pool -", "BndEvt__Box1_K2Node_ComponentBoundEvent_6_ComponentBeginOverlapSignature__DelegateSignature" },
        { "VeryEasybutton", "very easy", "BndEvt__Box2_K2Node_ComponentBoundEvent_4_ComponentBeginOverlapSignature__DelegateSignature" },
    },
}

local board = { items = {}, sig = "", hover = nil, acc = 0.0, lastClick = 0.0, clock = 0.0, lit = false }

local ZERO = { X = 0.0, Y = 0.0, Z = 0.0 }
local WORLD_AXES = { { X = 1, Y = 0, Z = 0 }, { X = 0, Y = 1, Z = 0 }, { X = 0, Y = 0, Z = 1 } }

local function axes3(c)
    local f, r, u = c:GetForwardVector(), c:GetRightVector(), c:GetUpVector()
    return { { X = f.X, Y = f.Y, Z = f.Z }, { X = r.X, Y = r.Y, Z = r.Z }, { X = u.X, Y = u.Y, Z = u.Z } }
end

local function compBox(cc, pad)
    local ok, ext = pcall(function() return cc:GetScaledBoxExtent() end)
    if not ok or not ext or not ext.X then return nil end
    local c = cc:K2_GetComponentLocation()
    return { c = { X = c.X, Y = c.Y, Z = c.Z }, ax = axes3(cc), e = { ext.X + pad, ext.Y + pad, ext.Z + pad } }
end

local function cubeAt(cc, half)
    local c = cc:K2_GetComponentLocation()
    return { c = { X = c.X, Y = c.Y, Z = c.Z }, ax = WORLD_AXES, e = { half, half, half } }
end

local function actorBox(a)
    local cc = get(a, "CollisionComponent")
    if cc then
        local b = compBox(cc, 2)
        if b then return b end
    end
    local o, e = {}, {}
    a:GetActorBounds(false, o, e, false)
    if not o.X or not e.X then return nil end
    return { c = { X = o.X, Y = o.Y, Z = o.Z }, ax = WORLD_AXES, e = { e.X + 2, e.Y + 2, e.Z + 2 } }
end

local function handNow()
    local h = FindFirstOf("GraspingHand_C")
    if valid(h) then return h end
    return nil
end

local function callBp(obj, fn, ...)
    local f = obj[fn]
    if not f then return false end
    f(obj, ...)
    return true
end

local function addLevelBoard(items, lvl)
    for _, cls in ipairs({ "TriggerBox", "TriggerVolume" }) do
        local list = FindAllOf(cls)
        if list then
            for _, a in ipairs(list) do
                if valid(a) then
                    local def = BOARD[a:GetFName():ToString()]
                    if def then
                        local ok, b = pcall(actorBox, a)
                        if ok and b then
                            items[#items + 1] = { owner = a, label = def[1], box = b, act = function(h) return callBp(lvl, def[2], a, h) end }
                        end
                    end
                end
            end
        end
    end
end

local function addCompMenus(items, list, defs)
    for _, m in ipairs(list) do
        for _, d in ipairs(defs) do
            local comp = get(m, d[1])
            if comp then
                local ok, b = pcall(compBox, comp, 1)
                if ok and b then
                    items[#items + 1] = { owner = m, label = d[2], box = b, act = function(h)
                        local tip = get(h, "Fingertip")
                        if not tip then return false end
                        return callBp(m, d[3], comp, h, tip, 0, false, {})
                    end }
                end
            end
        end
    end
end

local function addDisclaimers(items, list)
    for _, a in ipairs(list) do
        local btn = get(a, "button")
        if btn then
            local ok, b = pcall(cubeAt, btn, 14)
            if ok and b then
                items[#items + 1] = { owner = a, label = "continue", box = b, act = function(h)
                    local root = get(h, "RootComponent")
                    return callBp(a, "ReceiveHit", btn, h, root, false, ZERO, ZERO, ZERO, {})
                end }
            end
        end
    end
end

local function liveList(cls)
    local out = {}
    local list = FindAllOf(cls)
    if list then for _, a in ipairs(list) do if valid(a) then out[#out + 1] = a end end end
    return out
end

local function refreshBoard()
    local lvl = FindFirstOf("Map_Beta_Basement_C")
    if not valid(lvl) then lvl = nil end
    local found = {}
    for cls, defs in pairs(COMP_MENUS) do found[#found + 1] = { list = liveList(cls), defs = defs } end
    local discs = liveList("BPdisclaimer_C")
    local sig = lvl and string.format("%x", lvl:GetAddress()) or "-"
    for _, f in ipairs(found) do for _, m in ipairs(f.list) do sig = sig .. string.format(":%x", m:GetAddress()) end end
    for _, d in ipairs(discs) do sig = sig .. string.format(";%x", d:GetAddress()) end
    if sig == board.sig then return end
    board.sig = sig
    local items = {}
    if lvl then pcall(addLevelBoard, items, lvl) end
    for _, f in ipairs(found) do
        local okW, eW = pcall(addCompMenus, items, f.list, f.defs)
        if not okW then log("menu failed: " .. tostring(eW)) end
    end
    pcall(addDisclaimers, items, discs)
    board.items = items
    board.hover = nil
    if #items > 0 then log("clickable menus ready, " .. #items .. " spots") end
end

local function rayBox(o, d, b)
    local px, py, pz = o.X - b.c.X, o.Y - b.c.Y, o.Z - b.c.Z
    local tmin, tmax = -math.huge, math.huge
    for i = 1, 3 do
        local ax, e = b.ax[i], b.e[i]
        local po = px * ax.X + py * ax.Y + pz * ax.Z
        local dd = d.X * ax.X + d.Y * ax.Y + d.Z * ax.Z
        if math.abs(dd) < 1e-6 then
            if po < -e or po > e then return nil end
        else
            local t1, t2 = (-e - po) / dd, (e - po) / dd
            if t1 > t2 then t1, t2 = t2, t1 end
            if t1 > tmin then tmin = t1 end
            if t2 < tmax then tmax = t2 end
            if tmin > tmax then return nil end
        end
    end
    if tmax < 0 then return nil end
    if tmin < 0 then return 0 end
    return tmin
end

local function blocked(p, fr, t)
    if not valid(ksl) then ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
    local e = { X = fr.C.X + fr.F.X * t, Y = fr.C.Y + fr.F.Y * t, Z = fr.C.Z + fr.F.Z * t }
    local hit = {}
    local col = { R = 0, G = 0, B = 0, A = 0 }
    local ign = { p }
    if valid(current) then ign[2] = current end
    local ok, wasHit = pcall(function() return ksl:LineTraceSingle(p, fr.C, e, 0, false, ign, 0, hit, true, col, col, 0.0) end)
    if not ok or not wasHit then return false end
    local d = hit.Distance
    if type(d) ~= "number" then return false end
    return d < t - 18
end

local function pick(p)
    if #board.items == 0 then return nil end
    local cam = get(p, "VRReplicatedCamera")
    if not cam then return nil end
    local fr = camFrame(cam)
    local best, bt = nil, 450
    for _, it in ipairs(board.items) do
        if valid(it.owner) then
            local t = rayBox(fr.C, fr.F, it.box)
            if t and t < bt then best, bt = it, t end
        end
    end
    if best and blocked(p, fr, bt) then return nil end
    return best
end

local function setHint(p, it)
    if not valid(hud.hint) then
        local ok, a = pcall(spawnText, p, "", 0.15, { R = 235, G = 235, B = 235, A = 255 }, 1, 0)
        if not ok then return end
        hud.hint = a
        pcall(function() hud.hint.RootComponent:K2_SetRelativeLocationAndRotation({ X = 12.0, Y = 0.0, Z = -0.32 }, { Pitch = 0.0, Yaw = 180.0, Roll = 0.0 }, false, {}, true) end)
    end
    pcall(function() hud.hint.TextRender:K2_SetText(FText(it and it.label or "")) end)
    local lit = it ~= nil
    if lit ~= board.lit and valid(hud.dot) then
        board.lit = lit
        local c = lit and { R = 240, G = 240, B = 240, A = 255 } or { R = 64, G = 64, B = 64, A = 255 }
        pcall(function() hud.dot.TextRender:SetTextRenderColor(c) end)
    end
end

boardHover = function(p, dt)
    board.clock = board.clock + dt
    board.acc = board.acc + dt
    if board.acc < 0.08 then return end
    board.acc = 0.0
    if #board.items == 0 then
        if board.hover or board.lit then board.hover = nil setHint(p, nil) end
        return
    end
    local it = pick(p)
    if it ~= board.hover then
        board.hover = it
        setHint(p, it)
    end
end

local function press(it)
    if not it or not valid(it.owner) then return false end
    local hand = handNow()
    if not hand then log("no hand to press " .. it.label .. " with") return false end
    local ok, done = pcall(it.act, hand)
    if not ok then log("couldn't press " .. it.label .. ": " .. tostring(done)) return false end
    if not done then log("nothing to call for " .. it.label) return false end
    log("pressed " .. it.label)
    return true
end

local clickMaps = nil
local pausedNow = nil

local function clickBoard()
    local p = pawn()
    if not p then return end
    if pausedNow and pausedNow(p) then return end
    if clickMaps and clickMaps(p) then return end
    if #board.items == 0 then return end
    if board.clock - board.lastClick < 0.3 then return end
    local it = pick(p)
    if not it then return end
    board.lastClick = board.clock
    press(it)
end

local function startBoard()
    for _, it in ipairs(board.items) do
        if it.label == "start" then press(it) return end
    end
end

local refreshAt = 0.0


local MAPS = {
    { "main room", "Map_Beta_Basement" },
    { "restart this map", nil },
    { "paint thinner", "Map_Beta_Apartment" },
    { "heartbreaker", "Map_CompoundArena" },
    { "jumper", "Map_Arena_Jumper" },
    { "believer", "Map_SlumArena" },
    { "homewrecker", "Map_Homewrecker_Arena" },
    { "dreamcatcher", "Map_Beta_WoodsArena" },
    { "white noise", "Map_Sandbox" },
    { "black site", "Map_Sandbox_Nu_OPT" },
    { "cold roller", "Map_FuturisticSandbox" },
    { "gray matter", "Map_Fy_World" },
    { "doppelganger", "Map_Doppleganger" },
}

local maps = { open = false, sel = 1, here = "", leaving = false }

local function levelName(p)
    if not valid(gstat) then gstat = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    local ok, n = pcall(function() return gstat:GetCurrentLevelName(p, true):ToString() end)
    if ok and n then return n end
    return ""
end

local function drawMaps(p)
    if not valid(hud.maps) then
        local ok, a = pcall(spawnText, p, "", 0.26, { R = 235, G = 235, B = 235, A = 255 }, 1, 1)
        if not ok then log("map menu text failed: " .. tostring(a)) return end
        hud.maps = a
        pcall(function() hud.maps.RootComponent:K2_SetRelativeLocationAndRotation({ X = 12.0, Y = 0.0, Z = 0.6 }, { Pitch = 0.0, Yaw = 180.0, Roll = 0.0 }, false, {}, true) end)
    end
    local lines = { "where to?", " " }
    for i, m in ipairs(MAPS) do
        local name = m[1]
        if m[2] and m[2] == maps.here then name = name .. " (here)" end
        if i == maps.sel then lines[#lines + 1] = "> " .. name .. " <" else lines[#lines + 1] = name end
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = "scroll to pick, click to go"
    pcall(function() hud.maps.TextRender:K2_SetText(FText(table.concat(lines, "<br>"))) end)
    pcall(function() hud.maps:SetActorHiddenInGame(false) end)
end

local function hideMaps()
    maps.open = false
    if valid(hud.maps) then pcall(function() hud.maps:SetActorHiddenInGame(true) end) end
end

local function openMaps(p)
    maps.open = true
    maps.here = levelName(p)
    drawMaps(p)
end

local function travel(p)
    local m = MAPS[maps.sel]
    if not m or maps.leaving then return end
    local target = m[2] or maps.here
    if target == "" then return end
    hideMaps()
    maps.leaving = true
    if not valid(gstat) then gstat = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    pcall(function() gstat:SetGlobalTimeDilation(p, 1.0) end)
    dil, dilSet = 1.0, 1.0
    pcall(function() p.CustomTimeDilation = 1.0 end)
    pcall(function() p:CallLoadingScreen(0) end)
    log("going to " .. target)
    later(2200, function()
        maps.leaving = false
        local q = pawn() or p
        gstat:OpenLevel(q, FName(target), true, "")
    end)
end

local function wheel(pc, keyName)
    local ok, v = pcall(function() return pc:WasInputKeyJustPressed({ KeyName = FName(keyName) }) end)
    return ok and v == true
end

mapTick = function(p, pc)
    if not maps.open or not valid(pc) then return end
    local step = 0
    if wheel(pc, "MouseScrollUp") then step = step - 1 end
    if wheel(pc, "MouseScrollDown") then step = step + 1 end
    if step ~= 0 then
        maps.sel = ((maps.sel - 1 + step) % #MAPS) + 1
        drawMaps(p)
    end
end

clickMaps = function(p)
    if not maps.open then return false end
    travel(p)
    return true
end


local function isPaused(p)
    if not valid(gstat) then gstat = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    local ok, v = pcall(function() return gstat:IsGamePaused(p) end)
    return ok and v == true
end

local pauseMenu = nil

local function setPaused(p, on)
    if not valid(gstat) then gstat = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    if on and maps.open then hideMaps() end
    gstat:SetGamePaused(p, on)
    local pc = p:GetController()
    if valid(pc) then
        local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        pcall(function() pc.bShowMouseCursor = on end)
        if valid(wbl) then
            if on then
                local ok, e = pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false) end)
                if not ok then log("mouse unlock failed: " .. tostring(e)) end
            else
                local ok, e = pcall(function() wbl:SetInputMode_GameOnly(pc) end)
                if not ok then log("mouse lock failed: " .. tostring(e)) end
            end
        end
    end
    if pauseMenu then pcall(pauseMenu, p, on) end
    log(on and "paused" or "unpaused")
end

local function togglePause()
    local p = pawn()
    if not p or maps.leaving then return end
    setPaused(p, not isPaused(p))
end

pausedNow = isPaused


local function modDir()
    local ok, src = pcall(function() return debug.getinfo(1, "S").source end)
    if ok and type(src) == "string" then
        src = src:gsub("^@", "")
        local d = src:match("^(.*)[\\/][Ss]cripts[\\/][^\\/]+$")
        if d then return d end
    end
    return "ue4ss\\Mods\\FlatLoadout"
end

local PMX = (function()

local FOV_MIN, FOV_MAX = 60, 120

local function settingsPath()
    return modDir() .. "\\settings.txt"
end

local function loadSettings()
    if SET.loaded then return end
    SET.loaded = true
    local f = io.open(settingsPath(), "r")
    if not f then return end
    for line in f:lines() do
        local v = line:match("^fov=(%d+)")
        if v then SET.fov = math.max(FOV_MIN, math.min(FOV_MAX, tonumber(v))) end
        local a = line:match("^arms=(%a+)")
        if a == "classic" or a == "new" then SET.arms = a end
    end
    f:close()
    if SET.fov then log("fov " .. SET.fov) end
end

local function saveSettings()
    local f = io.open(settingsPath(), "w")
    if not f then log("couldn't save settings") return end
    f:write("fov=" .. tostring(SET.fov or 90) .. "\n")
    f:write("arms=" .. (SET.arms or "new") .. "\n")
    f:close()
end

local PM = { page = nil, items = {}, hover = nil, open = false }
local PM_D = 12.0
local GRAY = { R = 150, G = 150, B = 150, A = 255 }
local WHITE = { R = 245, G = 245, B = 245, A = 255 }
local HOT = { R = 255, G = 214, B = 90, A = 255 }

local function curFov(p)
    local f = 90.0
    pcall(function() local v = p.VRReplicatedCamera.FieldOfView if type(v) == "number" and v > 10 then f = v end end)
    return f
end

local function applyFov(p)
    if not SET.fov then return end
    pcall(function() p.VRReplicatedCamera:SetFieldOfView(SET.fov) end)
    ads.fovSet = nil
    pcall(placeHud, p)
end

local function pmClear()
    for _, it in ipairs(PM.items) do
        if valid(it.actor) then pcall(function() it.actor:K2_DestroyActor() end) end
    end
    PM.items = {}
    PM.hover = nil
end

local function pmAdd(p, text, y, z, size, id)
    local ok, a = pcall(spawnText, p, text, size, id and GRAY or WHITE, 1, 1)
    if not ok or not valid(a) then return end
    pcall(function() a.RootComponent:K2_SetRelativeLocationAndRotation({ X = PM_D, Y = y, Z = z }, { Pitch = 0.0, Yaw = 180.0, Roll = 0.0 }, false, {}, true) end)
    PM.items[#PM.items + 1] = { actor = a, id = id, y = y, z = z, size = size, len = #text }
end

local function pmBuild(p, page)
    pmClear()
    PM.page = page
    if page == "main" then
        pmAdd(p, "paused", 0.0, 1.5, 0.55, nil)
        pmAdd(p, "resume", 0.0, 0.5, 0.36, "resume")
        pmAdd(p, "settings", 0.0, -0.1, 0.36, "settings")
    elseif page == "settings" then
        local f = math.floor((SET.fov or curFov(p)) + 0.5)
        pmAdd(p, "settings", 0.0, 1.5, 0.55, nil)
        pmAdd(p, "field of view", 0.0, 0.75, 0.3, nil)
        pmAdd(p, "<", -1.1, 0.2, 0.42, "fovdown")
        pmAdd(p, tostring(f), 0.0, 0.2, 0.42, nil)
        pmAdd(p, ">", 1.1, 0.2, 0.42, "fovup")
        pmAdd(p, "pistol arms", 0.0, -0.45, 0.3, nil)
        pmAdd(p, SET.arms == "classic" and "< classic >" or "< new >", 0.0, -0.95, 0.36, "arms")
        pmAdd(p, "back", 0.0, -1.7, 0.36, "back")
    end
end

local function pmMouse(p)
    local wll = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    if not valid(wll) then return nil end
    local ok, m = pcall(function() return wll:GetMousePositionOnViewport(p) end)
    local ok2, sz = pcall(function() return wll:GetViewportSize(p) end)
    local ok3, sc = pcall(function() return wll:GetViewportScale(p) end)
    if not ok or not ok2 or not m or not sz or not m.X or not sz.X then return nil end
    if not ok3 or type(sc) ~= "number" or sc <= 0 then sc = 1.0 end
    return m.X * sc, m.Y * sc, sz.X, sz.Y
end

local function pmPick(p)
    local mx, my, w, h = pmMouse(p)
    if not mx then return nil end
    local ppu = (w * 0.5) / (PM_D * math.tan(math.rad(curFov(p) * 0.5)))
    local best = nil
    for _, it in ipairs(PM.items) do
        if it.id then
            local sx = w * 0.5 + it.y * ppu
            local sy = h * 0.5 - it.z * ppu
            local hw = math.max(it.len, 2) * it.size * 0.32 * ppu + 10
            local hh = it.size * 0.6 * ppu + 6
            if math.abs(mx - sx) < hw and math.abs(my - sy) < hh then best = it end
        end
    end
    return best
end

local function pmHover(p)
    if not PM.open then return end
    local it = pmPick(p)
    if it == PM.hover then return end
    if PM.hover and valid(PM.hover.actor) then pcall(function() PM.hover.actor.TextRender:SetTextRenderColor(GRAY) end) end
    PM.hover = it
    if it and valid(it.actor) then pcall(function() it.actor.TextRender:SetTextRenderColor(HOT) end) end
end

local function pmClick(p)
    if not PM.open then return false end
    local it = pmPick(p)
    if not it then return true end
    if it.id == "resume" then
        setPaused(p, false)
    elseif it.id == "settings" then
        pmBuild(p, "settings")
    elseif it.id == "back" then
        pmBuild(p, "main")
    elseif it.id == "fovdown" or it.id == "fovup" then
        local f = SET.fov or math.floor(curFov(p) + 0.5)
        f = f + (it.id == "fovup" and 5 or -5)
        f = math.max(FOV_MIN, math.min(FOV_MAX, f))
        SET.fov = f
        applyFov(p)
        pcall(saveSettings)
        pmBuild(p, "settings")
        log("fov set to " .. f)
    elseif it.id == "arms" then
        SET.arms = SET.arms == "classic" and "new" or "classic"
        pcall(saveSettings)
        pmBuild(p, "settings")
        log("pistol arms " .. SET.arms)
    end
    return true
end

pauseMenu = function(p, on)
    PM.open = on
    if on then pmBuild(p, "main") else pmClear() PM.page = nil end
end

LoopAsync(50, function()
    if PM.open then
        ExecuteInGameThread(function()
            local p = pawn()
            if p then pcall(pmHover, p) end
        end)
    end
    return false
end)
    return { loadSettings = loadSettings, applyFov = applyFov, pmClick = pmClick, PM = PM }
end)()

local function track()
    local p = pawn()
    if not p then return end
    hookTick()
    remapFire()
    if not SET.loaded then
        pcall(PMX.loadSettings)
        if SET.fov then PMX.applyFov(p) end
    end
    if not firstReset then
        firstReset = true
        later(1500, function() local q = pawn() if q then resetHands(q) end end)
    end
    ensureHud(p)
    if board.clock >= refreshAt then
        refreshAt = board.clock + 1.5
        pcall(refreshBoard)
    end
    for _, g in ipairs({ current, get(p, "RighthndGrippedactor"), get(p, "LefthndGrippedactor") }) do
        if valid(g) and className(g):lower():find("skel") and not RIG.owns(g) then pcall(topUp, g) end
    end
    local ok, sg = pcall(function() return p.StickyGrip end)
    if ok and sg == false then pcall(function() p.StickyGrip = true end) end
    if leftLocked and not valid(current) then
        leftLocked = nil
        targetL = IDLE_L
        targetR = IDLE_R
        mode = "idle"
    end
    for _, n in ipairs({ "RighthndGrippedactor", "LefthndGrippedactor" }) do
        local a = get(p, n)
        if isWeapon(a) then
            local known = false
            for _, s in ipairs(LOADOUT) do if same(get(p, s.prop), a) then known = true end end
            for _, b in ipairs(extras) do if same(b, a) then known = true end end
            if not known then
                extras[#extras + 1] = a
                if #extras > 5 then table.remove(extras, 1) end
                log("added " .. pretty(a))
            end
        end
    end
end

LoopAsync(500, function()
    ExecuteInGameThread(function() pcall(track) end)
    return false
end)

local keys = { Key.ONE, Key.TWO, Key.THREE, Key.FOUR, Key.FIVE, Key.SIX, Key.SEVEN, Key.EIGHT, Key.NINE }
for i, k in ipairs(keys) do
    RegisterKeyBind(k, function() now(function() equip(i) end) end)
end

RegisterKeyBind(Key.TAB, function()
    now(function()
        local p = pawn()
        if not p then return end
        if maps.open then hideMaps() else openMaps(p) end
    end)
end)

RegisterKeyBind(Key.ZERO, function()
    now(function()
        local p = pawn()
        if not p then return end
        if leftLocked then
            pcall(function() grip(p, p.LeftMotionController, p.RightMotionController, p.GrabSphereLeft, false) end)
            leftLocked = nil
        end
        pcall(function() grip(p, p.RightMotionController, p.LeftMotionController, p.GrabSphereRight, false) end)
        p.GripHeld_R = false
        current = nil
        mode = "idle"
        targetR = IDLE_R
        targetL = IDLE_L
        later(60, function()
            local q = pawn()
            if not q then return end
            for _, s in ipairs(LOADOUT) do
                local a = get(q, s.prop)
                local h = get(q, s.holster)
                if a and h then
                    pcall(function() a.RootComponent:SetSimulatePhysics(false) end)
                    pcall(function() a:K2_AttachToComponent(h, FName("None"), 2, 2, 1, false) end)
                end
            end
            log("reset loadout")
        end)
    end)
end)

RegisterKeyBind(Key.C, function() crouchToggle = not crouchToggle end)

RegisterKeyBind(Key.LEFT_MOUSE_BUTTON, function()
    now(function()
        local p = pawn()
        if p and PMX.PM.open then PMX.pmClick(p) return end
        clickBoard()
    end)
end)

RegisterKeyBind(Key.RETURN, function()
    now(function()
        local p = pawn()
        if p and maps.open then travel(p) else startBoard() end
    end)
end)

RegisterKeyBind(Key.ESCAPE, function() now(togglePause) end)

RegisterKeyBind(Key.R, { ModifierKey.CONTROL }, function()
    now(function()
        local p = pawn()
        if p then resetHands(p) end
    end)
end)

log("loaded")
