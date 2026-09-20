extends Node
var music: AudioStreamPlayer
var voices: Array[AudioStreamPlayer3D]=[]
var streams: Dictionary={}
var last_play: Dictionary={}
var music_enabled:=true
var effects_enabled:=true
func _ready() -> void:
 for name in ["rifle","mg","tank","mortar","rocket","explosion","impact","quiet_instrumental"]:
  streams[name]=AudioManager._load_wav("res://assets/audio/battlefield/"+name+".wav")
 music=AudioStreamPlayer.new()
 add_child(music)
 music.stream=streams.quiet_instrumental
 music.stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
 music.stream.loop_end=music.stream.data.size()/2
 music.volume_db=-18
 music.play()
 for i in 12:
  var voice:=AudioStreamPlayer3D.new()
  voice.max_distance=3500
  voice.unit_size=150
  voice.max_db=-4
  add_child(voice)
  voices.append(voice)
func play_weapon(kind: String,p: Vector3,impact:=false) -> void:
 if not effects_enabled: return
 var sound:="explosion" if impact and kind in ["tank","mortar","antitank","engineer","howitzer","spg","mlrs","bomber"] else "impact" if impact else "rocket" if kind in ["antitank","mlrs","fighter"] else kind if streams.has(kind) else "rifle"
 var now:=Time.get_ticks_msec()
 if now-int(last_play.get(sound,-1000))<90: return
 last_play[sound]=now
 for voice in voices:
  if voice.playing: continue
  voice.stream=streams[sound]
  voice.global_position=p
  voice.volume_db=-10 if sound in ["tank","explosion"] else -17
  voice.pitch_scale=randf_range(0.94,1.06)
  voice.play()
  return
func set_music(enabled: bool) -> void:
 music_enabled=enabled
 music.stream_paused=not enabled
func set_effects(enabled: bool) -> void:
 effects_enabled=enabled
 if not enabled:
  for voice in voices: voice.stop()

func _exit_tree() -> void:
 if is_instance_valid(music):
  music.stop()
  music.stream=null
 for voice in voices:
  if is_instance_valid(voice):
   voice.stop()
   voice.stream=null
 streams.clear()
