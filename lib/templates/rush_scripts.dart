/// Ember Script source for the "Ember Rush" template (editable in the Script
/// workspace once a project is created from it).
const Map<String, String> rushScripts = {
  'rush_game.ember': _game,
  'rush_player.ember': _player,
  'rush_camera.ember': _camera,
  'rush_traffic.ember': _traffic,
  'rush_boost.ember': _boost,
  'rush_garage.ember': _garage,
};

const _game = r'''
// Ember Rush: an endless night drive through a neon city. Weave through the
// traffic, skim past cars for near misses (points and nitro), pick up boost
// crystals, and see how far you get before you crash.
//
// The street never ends because nothing is made or thrown away while you
// drive: road pieces, lamps, buildings and cars that fall behind the camera
// are moved ahead, out of sight in the fog, and used again.
var art = "assets/templates/rush/";
var lanes = [-5.25, -1.75, 1.75, 5.25];
var startSpeed = 24.0;      // m/s at the start (about 86 km/h)
var topCruise = 60.0;       // the cruise speed builds up to this (216 km/h)
var speedUpEvery = 50.0;    // metres driven for each +1 m/s of cruise speed
var laneSpeeds = [18.0, 15.0, 12.5, 10.0];   // traffic, left lane fastest
var spawnAhead = 230.0;     // new things appear this far ahead (in the fog)
var nearMissGap = 1.4;      // metres between the cars' sides that count as a near miss
var crashes = true;         // false: drive through everything (to try out a change)
var buildingKinds = ["tower", "office", "hotel", "apartment", "shop", "tower", "office", "apartment", "billboard"];
var trafficKinds = ["sedan", "sedan", "sedan", "taxi", "taxi", "van", "van", "bus"];
var paints = ["#94A3B8", "#E2E8F0", "#334155", "#B91C1C", "#1D4ED8", "#047857", "#7C3AED", "#F59E0B", "#0F172A"];
var footprints = {"tower": 14, "office": 18, "hotel": 14, "apartment": 12, "shop": 16, "billboard": 13};
var depths = {"tower": 14, "office": 16, "hotel": 14, "apartment": 13, "shop": 12, "billboard": 1};

var state = "countdown";    // countdown, race, crashed, over
var distance = 0.0;
var score = 0.0;
var nearMisses = 0;
var combo = 0;
var topSpeed = 0.0;
var nitro = 50.0;
var cruise = 24.0;
var mult = 1.0;

var player = null;
var cam = null;
var roads = [];
var lamps = [];
var skyline = [];
var sides = [[], []];       // the buildings on the left and on the right
var sideEnd = [0.0, 0.0];   // the far end of each row of buildings
var active = [];            // traffic on the road
var parked = [];            // traffic waiting to be used
var boosts = [];
var works = [];
var countdown = 3.0;        // seconds to GO (the camera swoops in meanwhile)
var _beeps = 3;
var _banner = 0.0;
var _comboTime = 0.0;
var _untilTraffic = 0.0;
var _untilBoost = 300.0;
var _untilWorks = 1300.0;
var _lastZ = 0.0;
var _crashTime = 0.0;

void onStart() {
  Game.paused = false;
  player = find("Player");
  cam = find("Camera");
  roads = findAll("road");
  lamps = findAll("lamp");
  skyline = findAll("skyline");
  boosts = findAll("boost");
  works = findAll("works");
  parked = findAll("traffic");
  for (var p in parked) p.call("park", player.z + 900);
  for (var b in boosts) b.z = player.z + 900;
  for (var w in works) w.z = player.z + 900;
  layoutCity();
  _lastZ = player.z;
  // Some traffic already on the road
  var z = player.z - 45;
  while (z > player.z - spawnAhead) {
    spawnTraffic(z);
    z -= randomRange(18, 30);
  }
  playMusic(art + "rush.wav", 0.45);
  setText("BestText", loadValue("rush_best", 0) > 0 ? "Best ${commas(loadValue("rush_best", 0))}" : "");
  banner("3", "A / D steer  ·  Space boost  ·  S brake", 1.0);
  playSound(art + "beep.wav", 0.5);
  hud();
}

// --- The city ---------------------------------------------------------------------

void layoutCity() {
  var all = findAll("building");
  for (var i = 0; i < all.length; i++) sides[i % 2].add(all[i]);
  for (var s = 0; s < 2; s++) {
    sideEnd[s] = player.z + 40;
    for (var b in sides[s]) placeBuilding(b, s);
  }
}

// A building of a random kind at the far end of one side of the street
void placeBuilding(b, s) {
  var kind = buildingKinds[randomInt(buildingKinds.length)];
  b.model.path = art + "models/" + kind + ".glb";
  var length = footprints[kind];
  var dir = s == 0 ? -1 : 1;
  var x = kind == "billboard" ? dir * 13 : dir * (11.5 + depths[kind] / 2);
  var z = sideEnd[s] - randomRange(2, 7) - length / 2;
  b.position = vec3(x, 0, z);
  b.scale = kind == "shop" || kind == "billboard" ? vec3(1, 1, 1) : vec3(1, randomRange(0.75, 1.3), 1);
  sideEnd[s] = z - length / 2;
}

void recycleCity() {
  var behind = player.z + 30;
  for (var r in roads) {
    if (r.z - 20 > behind) r.z = r.z - roads.length * 40;
  }
  for (var l in lamps) {
    if (l.z > behind) l.z = l.z - lamps.length / 2 * 40;
  }
  for (var k in skyline) {
    if (k.z > player.z - 20) k.z = k.z - skyline.length * 22;
  }
  for (var s = 0; s < 2; s++) {
    for (var b in sides[s]) {
      if (b.z - footprints["shop"] > behind) placeBuilding(b, s);
    }
  }
}

// --- Traffic ------------------------------------------------------------------------

// No car (or road works) in lane l within [window] metres of z
bool laneFree(l, z, window) {
  for (var c in active) {
    if (c.script.lane == l && abs(c.z - z) < window) return false;
  }
  for (var w in works) {
    if (abs(w.x - lanes[l]) < 1 && w.z > z - window - 10 && w.z < z + window) return false;
  }
  return true;
}

double laneSpeed(l) => laneSpeeds[l] + min(8, distance / 500);

void spawnTraffic(z) {
  if (parked.isEmpty) return;
  var free = [];
  for (var l = 0; l < 4; l++) {
    if (laneFree(l, z, 30)) free.add(l);
  }
  // Always leave a way through: never close three lanes at once
  if (free.length < 2) return;
  var l = free[randomInt(free.length)];
  if (!laneFree(l, z, 22)) return;
  var car = parked.removeLast();
  var kind = trafficKinds[randomInt(trafficKinds.length)];
  if (distance < 600 && kind == "bus") kind = "sedan";
  car.model.path = art + "models/" + kind + ".glb";
  if (kind == "sedan" || kind == "van") car.child("Body").mesh.color = paints[randomInt(paints.length)];
  var size = car.model.size;
  car.call("place", l, lanes[l], z, laneSpeed(l), size.x / 2, size.z / 2);
  active.add(car);
}

void updateTraffic() {
  var keep = [];
  for (var c in active) {
    var car = c.script;
    if (c.z > player.z + 30 || c.z < player.z - spawnAhead - 80) {
      c.call("park", player.z + 900);
      parked.add(c);
      continue;
    }
    keep.add(c);
    // Hit?
    var dx = abs(c.x - player.x);
    var dz = abs(c.z - player.z);
    if (state == "race" && dx < car.halfWidth + 0.9 && dz < car.halfLength + 2.15) {
      crash(c.x, c.z);
      return;
    }
    // Just passed it, closely: a near miss
    if (!car.passed && c.z > player.z) {
      car.passed = true;
      var gap = dx - car.halfWidth - 0.95;
      if (state == "race" && gap < nearMissGap) nearMiss();
    }
    // Now and then a car far ahead moves over a lane
    if (c.z < player.z - 70 && !car.changing && chance(0.002)) {
      var to = car.lane + (chance(0.5) ? 1 : -1);
      if (to >= 0 && to < 4 && laneFree(to, c.z, 16)) c.call("moveTo", to, lanes[to], laneSpeed(to));
    }
  }
  active = keep;
}

void nearMiss() {
  nearMisses++;
  combo++;
  _comboTime = 3.5;
  nitro = min(100, nitro + 12);
  score += 100 * mult;
  setText("ComboText", combo > 1 ? "NEAR MISS  ×$combo" : "NEAR MISS");
  playSound(art + "whoosh.wav", 0.5, pitch: 0.9 + min(combo, 8) * 0.05);
}

// --- Boost crystals and road works ----------------------------------------------------

void updatePickups(moved) {
  _untilBoost -= moved;
  if (_untilBoost <= 0) {
    _untilBoost = randomRange(350, 650);
    for (var b in boosts) {
      if (b.z > player.z) {
        var l = randomInt(4);
        if (laneFree(l, player.z - spawnAhead, 12)) b.position = vec3(lanes[l], 0, player.z - spawnAhead);
        break;
      }
    }
  }
  for (var b in boosts) {
    if (b.z > player.z + 900 - 1) continue;
    if (state == "race" && abs(b.x - player.x) < 1.7 && abs(b.z - player.z) < 2.6) {
      nitro = min(100, nitro + 35);
      score += 250 * mult;
      find("Pickup FX").particles.burst(30, b.position + vec3(0, 1, 0));
      playSound(art + "pickup.wav", 0.6);
      b.z = player.z + 900;
    } else if (b.z > player.z + 20) {
      b.z = player.z + 900;
    }
  }
  if (distance < 1200) return;
  _untilWorks -= moved;
  if (_untilWorks <= 0) {
    _untilWorks = randomRange(550, 950);
    for (var w in works) {
      if (w.z > player.z) {
        var l = randomInt(4);
        var z = player.z - spawnAhead - 10;
        if (laneFree(l, z, 40)) w.position = vec3(lanes[l], 0, z);
        break;
      }
    }
  }
  for (var w in works) {
    // The barrier is at the model's origin; the cones trail 9.5 m behind it (+Z)
    if (state == "race" && abs(w.x - player.x) < 1.6 + 0.9 && player.z < w.z + 9.5 + 2.1 && player.z > w.z - 0.3 - 2.1) crash(w.x, w.z + 4);
    if (w.z - 12 > player.z + 30 && w.z < player.z + 800) w.z = player.z + 900;
  }
}

// --- The race -------------------------------------------------------------------------

void onUpdate(dt) {
  if (Input.pressed("P") || Input.pressed("Escape") || Input.pad(1).pressed("start")) togglePause();
  if (Game.paused) return;
  if (_banner > 0) {
    _banner -= dt;
    if (_banner <= 0) banner("", "", 0);
  }
  if (state == "countdown") {
    countdown -= dt;
    if (countdown < _beeps - 1 && _beeps > 1) {
      _beeps--;
      banner("$_beeps", "", 1.0);
      playSound(art + "beep.wav", 0.5);
    }
    if (countdown <= 0) {
      state = "race";
      banner("GO!", "", 0.8);
      playSound(art + "go.wav", 0.6);
    }
    return;
  }
  var moved = _lastZ - player.z;
  _lastZ = player.z;
  recycleCity();
  updateTraffic();
  if (state == "race") {
    distance += moved;
    cruise = min(topCruise, startSpeed + distance / speedUpEvery);
    var speed = player.script.speed;
    topSpeed = max(topSpeed, speed);
    if (player.script.boosting) {
      nitro = max(0, nitro - 28 * dt);
      find("Boost FX").particles.burst(3, player.position + vec3(randomRange(-0.5, 0.5), 0.5, 2.3));
    }
    mult = (1 + min(combo, 8) * 0.25) * (player.script.boosting ? 2 : 1);
    score += moved * mult;
    _comboTime -= dt;
    if (_comboTime <= 0 && combo > 0) {
      combo = 0;
      setText("ComboText", "");
    }
    _untilTraffic -= moved;
    if (_untilTraffic <= 0) {
      _untilTraffic = max(13, 40 - distance / 110);
      spawnTraffic(player.z - spawnAhead);
    }
    updatePickups(moved);
  } else if (state == "crashed") {
    _crashTime -= dt;
    if (_crashTime <= 0) results();
  }
  hud();
}

void crash(x, z) {
  if (state != "race" || !crashes) return;
  state = "crashed";
  _crashTime = 1.8;
  player.call("crash", x);
  cam.call("shake", 1.2);
  find("Spark FX").particles.burst(70, vec3((x + player.x) / 2, 0.8, (z + player.z) / 2));
  playSound(art + "crash.wav", 0.9);
  banner("WRECKED", "", 1.8);
  setText("ComboText", "");
}

void results() {
  state = "over";
  var best = loadValue("rush_best", 0);
  var newBest = score > best;
  if (newBest) saveValue("rush_best", round(score));
  if (distance > loadValue("rush_far", 0)) saveValue("rush_far", round(distance));
  for (var n in ["ResultsPanel", "ResultsTitle", "ResultsLine", "ResultsStats", "ResultsBest", "RetryButton", "MenuButton"]) find(n).enabled = true;
  setText("ResultsTitle", newBest ? "NEW BEST!" : "WRECKED");
  setText("ResultsLine", "${km(distance)}   ·   ${commas(score)} points");
  setText("ResultsStats", "$nearMisses near misses   ·   top speed ${round(topSpeed * 3.6)} km/h");
  setText("ResultsBest", "Best ${commas(max(best, score))}   ·   farthest ${km(max(loadValue("rush_far", 0), distance))}");
}

// --- HUD and menus --------------------------------------------------------------------

String km(m) {
  var hundredths = round(m / 10);
  var frac = hundredths % 100;
  return "${hundredths ~/ 100}.${frac < 10 ? "0" : ""}$frac km";
}

String commas(n) {
  var s = "${round(n)}";
  var out = "";
  var count = 0;
  for (var i = s.length - 1; i >= 0; i--) {
    out = s.substring(i, i + 1) + out;
    count++;
    if (count % 3 == 0 && i > 0) out = "," + out;
  }
  return out;
}

void hud() {
  setText("DistanceText", km(distance));
  setText("ScoreText", commas(score));
  setText("MultText", mult > 1 ? "×$mult" : "");
  setText("SpeedText", "${round(player.script.speed * 3.6)}");
  find("NitroBar").bar.value = nitro;
}

void banner(title, subtitle, seconds) {
  setText("Banner", title);
  setText("Subtitle", subtitle);
  _banner = seconds;
}

void togglePause() {
  if (state == "over") return;
  var on = !Game.paused;
  Game.paused = on;
  for (var n in ["PausedText", "ResumeButton", "QuitButton"]) find(n).enabled = on;
}

void onUIAction(action) {
  if (action == "resume") togglePause();
  if (action == "retry") {
    Game.paused = false;
    restart();
  }
  if (action == "menu") {
    Game.paused = false;
    loadLevel("Garage");
  }
}
''';

const _player = r'''
// Your car. Steer with A / D or the arrows (or a stick), boost with Space or
// Shift (it uses nitro), brake with S or Down.
var steerSpeed = 12.0;      // sideways m/s at full lock
var steerResponse = 8.0;    // how quickly the steering follows the input
var roadHalf = 6.0;         // the car stays this close to the middle of the road
var boostExtra = 22.0;      // m/s more while boosting
var brakeSpeed = 12.0;      // braking slows the car down to this
var accel = 10.0;           // m/s² toward the cruise speed

var speed = 0.0;
var boosting = false;
var _side = 0.0;
var _spin = 0.0;
var _wasBoosting = false;
var game = null;

void onStart() {
  game = find("Race").script;
  self.child("Body").mesh.color = loadValue("rush_paint", "#F97316");
}

void onUpdate(dt) {
  if (Game.paused) return;
  if (game.state == "crashed" || game.state == "over") {
    // Spinning to a stop
    speed = max(0, speed - 32 * dt);
    self.z = self.z - speed * dt;
    self.yaw = self.yaw + _spin * dt;
    _spin = _spin * max(0, 1 - 2.5 * dt);
    boosting = false;
    return;
  }
  if (game.state != "race") return;

  var pad = Input.pad(1);
  var steer = Input.move.x;
  var wantBoost = Input.key("Space") || Input.key("Shift") || pad.button("a") || pad.trigger("right") > 0.5;
  var brake = Input.key("S") || Input.key("Down") || pad.button("b") || pad.trigger("left") > 0.5;
  boosting = wantBoost && !brake && game.nitro > 0;
  if (boosting && !_wasBoosting) playSound("assets/templates/rush/boost.wav", 0.55);
  _wasBoosting = boosting;

  var target = brake ? brakeSpeed : game.cruise + (boosting ? boostExtra : 0);
  var up = accel * (boosting ? 2.4 : 1) * dt;
  var down = accel * (brake ? 3 : 1.2) * dt;
  speed = speed + clamp(target - speed, -down, up);

  _side = _side + (steer * steerSpeed - _side) * min(1, steerResponse * dt);
  self.x = clamp(self.x + _side * dt, -roadHalf, roadHalf);
  self.z = self.z - speed * dt;
  // Nose into the turn, body leaning out of it
  self.yaw = -_side * 1.3;
  self.roll = _side * 0.35;
}

void crash(fromX) {
  _spin = fromX > self.x ? 260 : -260;
  self.roll = 0;
}
''';

const _camera = r'''
// The chase camera: behind and above the car, following it into turns. It
// pulls back and widens the view as the speed climbs, and swoops in during
// the countdown.
var height = 3.0;
var behind = 7.2;
var lookAhead = 14.0;

var _shake = 0.0;
var _x = 0.0;
var _intro = 1.0;
var p = null;
var game = null;

void onStart() {
  p = find("Player");
  game = find("Race").script;
  _x = p.x * 0.75;
}

void onUpdate(dt) {
  var speed = p.script.speed;
  var fast = clamp((speed - 20) / 45, 0, 1);
  if (game.state == "countdown") _intro = max(0, game.countdown / 3);
  else _intro = max(0, _intro - dt * 2);
  var ease = _intro * _intro;
  _x = _x + (p.x * 0.75 - _x) * min(1, 5 * dt);
  var at = vec3(_x - ease * 4, height + fast * 0.5 + ease * 5, p.z + behind + fast * 2.4 + ease * 12);
  if (_shake > 0) {
    _shake = _shake - dt;
    at = at + vec3(randomRange(-1, 1), randomRange(-1, 1), 0) * (_shake * 0.5);
  }
  self.position = at;
  self.lookAt(vec3(p.x * 0.85, 1.0, p.z - lookAhead), false);
  self.camera.fov = 62 + fast * 14 + (p.script.boosting ? 7 : 0);
}

void shake(amount) {
  _shake = amount;
}
''';

const _traffic = r'''
// A car in the traffic. It keeps to its lane at that lane's speed (so cars
// in one lane never run into each other) and sometimes moves over a lane
// when the race director finds the way clear.
var lane = 0;
var speed = 12.0;
var halfWidth = 1.0;
var halfLength = 2.3;
var passed = false;
var changing = false;
var parked = true;
var _toX = 0.0;
var race = null;

void onUpdate(dt) {
  if (parked || Game.paused) return;
  if (race == null) race = find("Race").script;
  var state = race.state;
  if (state != "race" && state != "crashed" && state != "over") return;
  self.z = self.z - speed * dt;
  if (changing) {
    var step = clamp(_toX - self.x, -2.4 * dt, 2.4 * dt);
    self.x = self.x + step;
    self.yaw = -step / dt * 2.5;
    if (abs(_toX - self.x) < 0.01) {
      changing = false;
      self.yaw = 0;
    }
  }
}

void place(l, x, z, s, hw, hl) {
  lane = l;
  speed = s;
  halfWidth = hw;
  halfLength = hl;
  passed = false;
  changing = false;
  parked = false;
  _toX = x;
  self.position = vec3(x, 0, z);
  self.yaw = 0;
}

void moveTo(l, x, s) {
  lane = l;
  speed = s;
  _toX = x;
  changing = true;
}

void park(z) {
  parked = true;
  self.z = z;
}
''';

const _boost = r'''
// A boost crystal: spins and bobs. Driving through it fills up the nitro.
var t = 0.0;

void onUpdate(dt) {
  t += dt;
  self.yaw = self.yaw + 150 * dt;
  self.child("Crystal").y = 0.2 * sin(t * 3);
}
''';

const _garage = r'''
// The title: the car parked in the street at night, the camera circling it.
// Pick a paint colour; it is saved and used on the road.
var paints = ["#F97316", "#22D3EE", "#A855F7", "#84CC16", "#E5E7EB"];
var radius = 7.5;
var t = 0.0;

void onStart() {
  Game.paused = false;
  playMusic("assets/templates/rush/rush.wav", 0.4);
  paint(loadValue("rush_paint", paints[0]));
  var best = loadValue("rush_best", 0);
  setText("BestText", best > 0 ? "Best ${best} points  ·  farthest ${round(loadValue("rush_far", 0) / 10) / 100} km" : "");
}

void onUpdate(dt) {
  t += dt;
  var cam = find("Camera");
  var a = t * 0.22 + 0.6;
  cam.position = vec3(sin(a) * radius, 2.3 + sin(t * 0.5) * 0.3, cos(a) * radius);
  cam.lookAt(vec3(0, 0.7, 0), false);
}

void paint(colour) {
  find("Player").child("Body").mesh.color = colour;
}

void onUIAction(action) {
  if (action == "play") loadLevel("Drive");
  if (action.startsWith("paint")) {
    var colour = paints[round(action.substring(5).toNumber())];
    saveValue("rush_paint", colour);
    paint(colour);
    playSound("assets/templates/rush/pickup.wav", 0.4);
  }
}
''';
