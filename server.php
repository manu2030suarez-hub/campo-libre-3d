<?php
// Ejecutar: C:\xampp\php\php.exe C:\xampp\htdocs\campolibre\server.php
set_time_limit(0);
$srv = stream_socket_server('tcp://0.0.0.0:8090', $en, $es) or die("Error: $es\n");
echo "Servidor listo en el puerto 8090\n";
$C = []; $rooms = []; $queueAt = 0; $nextRoom = 1;

function send($id, $data) {
  global $C;
  if (!isset($C[$id])) return;
  $m = json_encode($data); $n = strlen($m);
  $C[$id]['out'] .= "\x81" . ($n < 126 ? chr($n) : chr(126) . pack('n', $n)) . $m;
}
function cast($r, $data) { foreach ($r['p'] as $id => $p) send($id, $data); }
function drop($id) {
  global $C, $rooms;
  if (!isset($C[$id])) return;
  $r = $C[$id]['room'];
  if ($r && isset($rooms[$r])) unset($rooms[$r]['p'][$id]);
  fclose($C[$id]['s']); unset($C[$id]);
}
function message($id, $m) {
  global $C, $rooms;
  $t = $m['t'] ?? '';
  if ($t === 'cancel') { $C[$id]['wait'] = false; return; }
  if ($t === 'join') {
    $C[$id]['name'] = (preg_match('/^.{0,14}/u', preg_replace('/[^\p{L}\p{N}_ \-]/u', '', (string)($m['name'] ?? '')), $n) ? $n[0] : '') ?: "Jugador$id";
    $C[$id]['sk'] = max(0, min(2, (int)($m['sk'] ?? 0))); // personaje elegido
    $old = $C[$id]['room']; if ($old) unset($rooms[$old]['p'][$id]);
    $C[$id]['room'] = 0; $C[$id]['wait'] = true; return;
  }
  $r = $C[$id]['room'];
  if (!$r || !isset($rooms[$r]['p'][$id])) return;
  $now = microtime(true);
  $me = &$rooms[$r]['p'][$id];
  if ($t === 'ver' && $rooms[$r]['next'] && empty($rooms[$r]['ver'])) { // alguien quiere la repetición: se espera
    $rooms[$r]['ver'] = true; $rooms[$r]['next'] = max($rooms[$r]['next'], $now + 7.5); return;
  }
  if ($me['hp'] <= 0) return;
  if ($t === 'pos') {
    foreach (['x','y','z','a'] as $k) $me[$k] = (float)($m[$k] ?? 0);
    $me['w'] = !empty($m['w']); $me['c'] = !empty($m['c']); $me['ok'] = true; $me['p'] = !empty($m['p']); $me['g'] = substr((string)($m['g'] ?? 'ak'), 0, 8);
  }
  if ($t === 'gloo' && !$rooms[$r]['next'] && ($me['gn'] ?? 0) < 5 && $now - ($me['lg'] ?? 0) >= 0.8) {
    $me['lg'] = $now; $me['gn'] = ($me['gn'] ?? 0) + 1;
    $w = ['t'=>'gloo','id'=>$id.'_'.$me['gn'],'sk'=>max(0, min(1, (int)($m['sk'] ?? 0)))];
    foreach (['x','y','z','a'] as $k) $w[$k] = (float)($m[$k] ?? 0);
    foreach ($rooms[$r]['p'] as $o => $q) if ($o !== $id) send($o, $w);
  }
  if ($t === 'gdmg' && $now - ($me['lw'] ?? 0) >= 0.07) {
    $me['lw'] = $now;
    foreach ($rooms[$r]['p'] as $o => $q) if ($o !== $id) send($o, ['t'=>'gdmg','id'=>(string)($m['id'] ?? ''),'d'=>min(300, max(0, (float)($m['d'] ?? 0)))]);
  }
  if ($t === 'recarga' && $now - ($me['lr'] ?? 0) >= 1) {
    $me['lr'] = $now;
    foreach ($rooms[$r]['p'] as $o => $q) if ($o !== $id) send($o, ['t'=>'recarga']);
  }
  if ($t === 'bala' && $now - ($me['lb'] ?? 0) >= 0.07 && is_array($m['a'] ?? 0) && is_array($m['b'] ?? 0)) {
    $me['lb'] = $now;
    foreach ($rooms[$r]['p'] as $o => $q) if ($o !== $id) send($o, ['t'=>'bala','a'=>$m['a'],'b'=>$m['b']]);
  }
  if ($t === 'hit' && $now - $me['last'] >= 0.07 && $now > $rooms[$r]['start'] + 10 && !$rooms[$r]['next']) {
    $me['last'] = $now; $o = (int)($m['o'] ?? 0);
    if ($o !== $id && isset($rooms[$r]['p'][$o]) && $rooms[$r]['p'][$o]['hp'] > 0) {
      send($o, ['t'=>'dmg','from'=>$id,'d'=>min(300, max(0, (float)($m['d'] ?? 0))),'c'=>!empty($m['c'])]);
      $rooms[$r]['p'][$o]['hp'] -= min(300, max(0, (float)($m['d'] ?? 0)));
      if ($rooms[$r]['p'][$o]['hp'] <= 0) $me['kills']++;
    }
  }
}

while (true) {
  $read = [$srv]; $write = [];
  foreach ($C as $c) { $read[] = $c['s']; if ($c['out'] !== '') $write[] = $c['s']; }
  $ex = null;
  if (stream_select($read, $write, $ex, 0, 10000) > 0) {
    foreach ($read as $s) {
      if ($s === $srv) {
        if ($n = @stream_socket_accept($srv, 0)) {
          stream_set_blocking($n, false);
          $C[(int)$n] = ['s'=>$n,'in'=>'','out'=>'','hs'=>false,'room'=>0,'wait'=>false,'name'=>''];
        }
        continue;
      }
      $id = (int)$s;
      if (!isset($C[$id])) continue;
      $d = @fread($s, 8192);
      if ($d === '' || $d === false) { drop($id); continue; }
      $C[$id]['in'] .= $d;
      if (strlen($C[$id]['in']) > 65536) { drop($id); continue; }
      if (!$C[$id]['hs']) {
        if (strpos($C[$id]['in'], "\r\n\r\n") === false) continue;
        if (!preg_match('/Sec-WebSocket-Key: (\S+)/i', $C[$id]['in'], $k)) { drop($id); continue; }
        $acc = base64_encode(sha1($k[1] . '258EAFA5-E914-47DA-95CA-C5AB0DC85B11', true));
        $C[$id]['out'] .= "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: $acc\r\n\r\n";
        $C[$id]['hs'] = true; $C[$id]['in'] = ''; continue;
      }
      while (isset($C[$id]) && strlen($b = $C[$id]['in']) >= 6) {
        $op = ord($b[0]) & 15; $len = ord($b[1]) & 127; $off = 2;
        if ($len === 126) { $len = unpack('n', substr($b, 2, 2))[1]; $off = 4; }
        if ($op === 8 || $len === 127) { drop($id); break; }
        if (strlen($b) < $off + 4 + $len) break;
        $mask = substr($b, $off, 4); $txt = '';
        for ($i = 0; $i < $len; $i++) $txt .= $b[$off + 4 + $i] ^ $mask[$i % 4];
        $C[$id]['in'] = (string)substr($b, $off + 4 + $len);
        $m = json_decode($txt, true);
        if (is_array($m)) message($id, $m);
      }
    }
  }
  $now = microtime(true);
  // Emparejamiento: con 2 o más en cola, espera 5 s y empieza (máximo 8)
  $queue = array_keys(array_filter($C, fn($c) => $c['wait']));
  if (count($queue) < 2) $queueAt = 0; elseif (!$queueAt) $queueAt = $now;
  if ($now - ($qt ?? 0) > 0.3) {
    $qt = $now;
    foreach ($queue as $q) send($q, ['t'=>'queue','n'=>count($queue),'s'=>$queueAt ? max(0, (int)ceil(2 - ($now - $queueAt))) : 0]);
  }
  if ($queueAt && $now - $queueAt > 2) {
    $rid = $nextRoom++; $ids = array_slice($queue, 0, 2); $p = [];
    foreach ($ids as $i => $id) {
      $p[$id] = ['x'=>0,'y'=>0,'z'=>14,'a'=>0,'w'=>false,'ok'=>false,'kills'=>0,'hp'=>200,'last'=>0,'name'=>$C[$id]['name'],'sk'=>$C[$id]['sk']];
      $C[$id]['wait'] = false; $C[$id]['room'] = $rid;
    }
    $p[$ids[0]]['x'] = -12; $p[$ids[1]]['x'] = 12;
    $rooms[$rid] = ['p'=>$p,'start'=>$now,'tick'=>0,'n'=>1,'next'=>0,'score'=>[$ids[0]=>0,$ids[1]=>0]];
    foreach ($ids as $i => $id) send($id, ['t'=>'start','id'=>$id,'lado'=>$i]);
    $queueAt = 0;
  }
  foreach (array_keys($rooms) as $rid) {
    $r = &$rooms[$rid];
    if ($now - $r['tick'] < 0.033) { unset($r); continue; }
    $dt = $r['tick'] ? $now - $r['tick'] : 0; $r['tick'] = $now;
    // Zona: 20 s de calma y luego se cierra durante 100 s
    $zone = max(8, 90 - max(0, $now - $r['start'] - 25) * 0.8);
    $alive = [];
    foreach ($r['p'] as $id => &$p) {
      if ($p['hp'] > 0 && hypot($p['x'], $p['z'] - 14) > $zone) $p['hp'] -= 5 * $dt;
      if ($p['hp'] > 0) $alive[] = $p['name'];
    }
    unset($p);
    cast($r, ['t'=>'state','zone'=>$zone,'p'=>(object)$r['p'],'alive'=>count($alive)]);
    $win = 0; $over = false;
    if (count($r['p']) < 2) { // el rival se desconectó
      foreach ($r['p'] as $k => $q) $win = $k;
      $over = true;
    } elseif (!$r['next'] && count($alive) <= 1) { // fin de ronda
      foreach ($r['p'] as $k => $q) if ($q['hp'] > 0) $win = $k;
      if ($win) $r['score'][$win]++;
      $final = $win && $r['score'][$win] >= 4; // la última ronda: repetición + tabla
      $r['next'] = $now + ($final ? 11.5 : 4.3); $r['ver'] = false;
      cast($r, ['t'=>'round','win'=>$win]);
    } elseif ($r['next'] && $now >= $r['next']) {
      foreach ($r['score'] as $k => $v) if ($v >= 4) { $win = $k; $over = true; }
      if (!$over) {
        $r['n']++; $r['next'] = 0; $r['start'] = $now; $lado = -12;
        foreach ($r['p'] as &$p) { $p['hp'] = 200; $p['gn'] = 0; $p['x'] = $lado; $p['z'] = 14; $lado = 12; }
        unset($p);
        cast($r, ['t'=>'nueva','n'=>$r['n']]);
      }
    }
    if ($over) {
      cast($r, ['t'=>'end','id'=>$win,'winner'=>$r['p'][$win]['name'] ?? 'Nadie']);
      foreach ($r['p'] as $id => $p) $C[$id]['room'] = 0;
      unset($r, $rooms[$rid]); continue;
    }
    unset($r);
  }
  foreach (array_keys($C) as $id) {
    if ($C[$id]['out'] === '') continue;
    $n = @fwrite($C[$id]['s'], $C[$id]['out']);
    if ($n === false || strlen($C[$id]['out']) > 200000) drop($id);
    else $C[$id]['out'] = (string)substr($C[$id]['out'], $n);
  }
}
