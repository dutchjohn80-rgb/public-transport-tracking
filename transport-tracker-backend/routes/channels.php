<?php

use Illuminate\Support\Facades\Broadcast;

Broadcast::channel('transport-tracker', function () {
    return true;
});
