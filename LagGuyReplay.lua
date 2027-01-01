-- SXB Lag Guy reference replay (12.667s, 30fps)
-- LocalScript; no ServerScript/RemoteEvent. Screen-space path is approximate.
local P=game:GetService("Players").LocalPlayer
local RS=game:GetService("RunService")
local ch=P.Character or P.CharacterAdded:Wait()
local h=ch:WaitForChild("Humanoid")
local root=ch:WaitForChild("HumanoidRootPart")
local cam=workspace.CurrentCamera
local anim=ch:FindFirstChild("Animate")
local animator=h:FindFirstChildOfClass("Animator") or Instance.new("Animator",h)
local trace={
{0,.505,.665,0,"walk",1},{.4,.515,.675,0,"walk",1.12},{.8,.525,.685,0,"walk",1.25},{1.2,.535,.68,0,"walk",1.35},{1.6,.545,.675,0,"walk",1.4},
{2,.555,.665,0,"run",1.65},{2.4,.575,.65,0,"run",1.8},{2.8,.595,.635,0,"run",1.85},{3.2,.615,.625,0,"run",1.8},
{3.6,.635,.62,0,"walk",1.1},{4,.655,.615,0,"walk",1},{4.4,.675,.61,0,"walk",1},{4.8,.69,.605,0,"walk",1.05},{5.2,.7,.6,0,"walk",1.1},
{5.6,.705,.595,0,"trip",1},{6,.71,.58,-.25,"trip",1.1},{6.4,.72,.555,-.45,"jump",1.2},{6.8,.735,.515,-.3,"fall",1.35},
{7.2,.75,.485,.1,"fall",1.5},{7.6,.765,.455,.35,"fall",1.65},{8,.78,.425,.55,"fall",1.8},{8.4,.795,.395,.7,"fall",1.85},
{8.8,.805,.365,.85,"fall",1.9},{9.2,.815,.345,1,"fall",1.85},{9.6,.82,.33,1.15,"fall",1.7},{10,.815,.345,1.25,"fall",1.55},
{10.4,.8,.39,.75,"trip",1.1},{10.8,.785,.42,.3,"jump",1.25},{11.2,.775,.365,.1,"fall",1.55},{11.6,.765,.305,-.2,"fall",1.75},
{12,.755,.255,-.45,"fall",1.9},{12.4,.745,.205,-.7,"fall",2},{12.667,.74,.185,-.8,"fall",2}}
local function getTrack(kind)
 if not anim then return end
 local names={walk={"WalkAnim","walk"},run={"RunAnim","run"},jump={"JumpAnim","jump"},fall={"FallAnim","fall"},trip={"TripAnim","trip"}}
 for _,v in ipairs(anim:GetDescendants()) do if v:IsA("Animation") then
  for _,n in ipairs(names[kind]) do if v.Name:lower()==n:lower() then
   local ok,tr=pcall(function() return animator:LoadAnimation(v) end); if ok then return tr end
  end end
 end end
end
local tracks={}
for _,k in ipairs({"walk","run","jump","fall","trip"}) do tracks[k]=getTrack(k) end
tracks.trip=tracks.trip or tracks.fall
local function sample(t)
 local a,b=trace[1],trace[#trace]
 for i=1,#trace-1 do if t>=trace[i][1] and t<=trace[i+1][1] then a,b=trace[i],trace[i+1]; break end end
 local k=math.clamp((t-a[1])/math.max(b[1]-a[1],1e-5),0,1)
 return a[2]+(b[2]-a[2])*k,a[3]+(b[3]-a[3])*k,a[4]+(b[4]-a[4])*k,(k<.5 and a[5] or b[5]),a[6]+(b[6]-a[6])*k
end
local active
local function play(kind,speed)
 local tr=tracks[kind]
 if not tr then return end
 if active~=tr or not tr.IsPlaying then
  if active and active.IsPlaying then active:Stop(.04) end
  active=tr; tr.Looped=(kind=="walk" or kind=="run" or kind=="fall"); tr:Play(.04,1,speed)
 else tr:AdjustSpeed(speed) end
end
local started=os.clock()
local depth=24
local auto=h.AutoRotate; h.AutoRotate=false
if anim then anim.Disabled=true end
local conn
conn=RS.RenderStepped:Connect(function()
 if not ch.Parent or not root.Parent then conn:Disconnect(); return end
 local t=math.min(os.clock()-started,12.667)
 local x,y,roll,kind,speed=sample(t)
 local vp=cam.ViewportSize
 local ray=cam:ViewportPointToRay(x*vp.X,y*vp.Y)
 local pos=ray.Origin+ray.Direction*depth
 local xx,yy=sample(math.min(t+.08,12.667))
 local ray2=cam:ViewportPointToRay(xx*vp.X,yy*vp.Y)
 local p2=ray2.Origin+ray2.Direction*depth
 local d=p2-pos; if d.Magnitude<.001 then d=root.CFrame.LookVector end
 root.CFrame=CFrame.lookAt(pos,pos+d.Unit)*CFrame.Angles(0,0,roll)
 root.AssemblyLinearVelocity=Vector3.zero
 play(kind,speed)
 if t>=12.667 then conn:Disconnect(); h.AutoRotate=auto; if anim then anim.Disabled=false end end
end)

-- CI retrigger: frame-by-frame trace validation.
