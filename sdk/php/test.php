<?php
require __DIR__.'/Client.php';
$api = new Kiqside\Client($argv[1], 'fixture');
assert($api->health()['ok']);
assert($api->metrics() === 'sample 1');
assert($api->stats()['ok']);
assert($api->openapi()['ok']);
assert($api->probe()['ok']);
assert($api->job('a b')['ok']);
assert($api->workflow('a b')['ok']);
assert($api->signal('a b', 'go')['ok']);
try {
    $api->job('..');
    throw new Exception('Bad ID accepted');
} catch (InvalidArgumentException $e) {}
