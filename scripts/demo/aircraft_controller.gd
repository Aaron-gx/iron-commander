extends RefCounted
## Assisted flight using Godot's CharacterBody motion, not a flight simulator.
static func step(battle: Node3D,u: Dictionary,dt: float,desired_yaw: float,desired_pitch: float,throttle_delta: float) -> void:
 var body: CharacterBody3D=u.node

 u.throttle=clampf(float(u.throttle)+throttle_delta*dt*0.4,0,1)
 u.fuel=maxf(0,float(u.get("fuel",100.0))-float(u.throttle)*dt*0.03)
 if u.fuel<=0: u.throttle=0
 u.airspeed=move_toward(float(u.airspeed),float(u.throttle)*420,dt*55)
 var heading: Vector3=u.heading
 var old_yaw:=atan2(-heading.x,-heading.z)
 var yaw:=rotate_toward(old_yaw,desired_yaw,dt*(0.25+0.5*float(u.airspeed)/420))
 var turn:=angle_difference(old_yaw,yaw)/maxf(dt,0.001)
 u.bank=lerpf(float(u.bank),clampf(turn,-0.6,0.6),minf(1,dt*3))
 u.flight_pitch=move_toward(float(u.flight_pitch),clampf(desired_pitch,-0.6,0.6),dt*0.4)
 u.heading=Vector3(-sin(yaw),0,-cos(yaw))
 var lift:=smoothstep(100,160,float(u.airspeed))
 var velocity: Vector3=u.heading*cos(float(u.flight_pitch))*float(u.airspeed)
 velocity.y=sin(float(u.flight_pitch))*float(u.airspeed)*lift-(1-lift)*35
 body.velocity=velocity
 var previous:=body.position
 body.move_and_collide(velocity*dt)
 body.position.x=clampf(body.position.x,-battle.WORLD_X*0.49,battle.WORLD_X*0.49)
 body.position.z=clampf(body.position.z,-battle.WORLD_Z*0.49,battle.WORLD_Z*0.49)
 var floor_y: float=battle.surface_height(body.position.x,body.position.z)
 var was_airborne: bool=previous.y>battle.surface_height(previous.x,previous.z)+8
 if body.position.y<floor_y+2:
  if was_airborne and (velocity.y< -30 or u.airspeed>210):
   battle._hit_unit(u,u.max_hp,1.0)
   return
  body.position.y=floor_y+2
  u.bank=0.0
 body.rotation=Vector3(0,yaw+PI/2,0)
 body.rotate_object_local(Vector3.FORWARD,float(u.flight_pitch))
 body.rotate_object_local(Vector3.RIGHT,float(u.bank))
 u.moved=previous.distance_to(body.position)>0.01

static func autopilot(battle: Node3D,u: Dictionary,dt: float) -> void:
 if u.waypoint>=u.path.size() and u.airspeed<1: return
 var destination: Vector3=u.path[u.waypoint] if u.waypoint<u.path.size() else u.home+Vector3(cos(battle.elapsed*0.12)*600,280,sin(battle.elapsed*0.12)*600)
 destination.y=battle.surface_height(destination.x,destination.z)+280
 var diff: Vector3=destination-u.node.position
 if Vector2(diff.x,diff.z).length()<150 and u.waypoint<u.path.size(): u.waypoint+=1
 u.throttle=0.7
 var desired_pitch:=clampf(atan2(diff.y,Vector2(diff.x,diff.z).length()),-0.25,0.4)
 # Terrain look-ahead prevents the holding controller flying into rising ground.
 for distance in [150.0,300.0,600.0,900.0]:
  var ahead: Vector3=u.node.position+u.heading*distance
  var clearance: float=battle.surface_height(ahead.x,ahead.z)+160-u.node.position.y
  desired_pitch=maxf(desired_pitch,clampf(atan2(clearance,distance),-0.25,0.5))
 step(battle,u,dt,atan2(-diff.x,-diff.z),desired_pitch,0)
