<?php
// php tests/youtube-catalog.php
require_once __DIR__.'/../public_html/nu-mobile/youtube/catalog.php';
$id='AbcDEF12_-3';
$inputs=[
  $id,'https://youtu.be/'.$id.'?si=abc',
  'https://www.youtube.com/watch?v='.$id.'&t=5',
  'https://m.youtube.com/watch?v='.$id,
  'https://www.youtube.com/shorts/'.$id,
  'https://www.youtube.com/live/'.$id,
  'https://www.youtube-nocookie.com/embed/'.$id,
  '<iframe src="https://www.youtube.com/embed/'.$id.'?x=1&amp;y=2"></iframe>',
];
foreach($inputs as $input) if(nu_yt_id($input)!==$id) throw new RuntimeException('Parser failed');
foreach(['https://youtube.com.evil.test/watch?v='.$id,'https://youtube.com@evil.test/watch?v='.$id,'https://youtube.com/playlist?list='.$id,'https://youtube.com/watch?v[]='.$id,'javascript:alert(1)','https://youtu.be/a','https://youtube.com:88/watch?v='.$id] as $input) {
  try {nu_yt_id($input);}catch(InvalidArgumentException $e){continue;}
  throw new RuntimeException('Accepted invalid URL');
}
if(nu_yt_embed($id)!=='https://www.youtube.com/embed/'.$id.'?playsinline=1&autoplay=0') throw new RuntimeException('Incorrect embed');
echo "PASS: link, embed and invalid-source parsing.\n";
