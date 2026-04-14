<?php

use App\Http\Controllers\AuthController;
use App\Http\Controllers\AdminController;
use App\Http\Controllers\BusController;
use App\Http\Controllers\BusLocationController;
use App\Http\Controllers\DriverController;
use App\Http\Controllers\RouteController;
use App\Http\Controllers\TripController;
use Illuminate\Support\Facades\Route;

Route::get('/ping', function () {
    return response()->json([
        'message' => 'API is working',
    ]);
});

Route::post('/login', [AuthController::class, 'login']);

Route::get('/routes', [RouteController::class, 'index']);
Route::get('/routes/{route}', [RouteController::class, 'show']);
Route::get('/buses', [BusController::class, 'index']);
Route::get('/buses/{bus}', [BusController::class, 'show']);
Route::get('/buses/{bus}/eta', [BusController::class, 'eta']);
Route::get('/trips', [TripController::class, 'index']);
Route::get('/trips/active', [TripController::class, 'active']);
Route::get('/trips/{trip}', [TripController::class, 'show']);
Route::get('/bus-locations', [BusLocationController::class, 'index']);
Route::get('/buses/{bus}/location', [BusLocationController::class, 'latestForBus']);

Route::middleware('auth:sanctum')->group(function () {
    Route::get('/me', [AuthController::class, 'me']);
    Route::post('/logout', [AuthController::class, 'logout']);

    Route::middleware('role:driver,admin')->group(function () {
        Route::get('/driver/me/bus', [DriverController::class, 'myBus']);
        Route::get('/driver/me/active-trip', [DriverController::class, 'myActiveTrip']);
    });

    Route::middleware('role:admin')->group(function () {
        Route::get('/admin/overview', [AdminController::class, 'overview']);
        Route::get('/admin/drivers', [AdminController::class, 'drivers']);
        Route::post('/admin/drivers', [AdminController::class, 'storeDriver']);

        Route::post('/routes', [RouteController::class, 'store']);
        Route::put('/routes/{route}', [RouteController::class, 'update']);
        Route::patch('/routes/{route}', [RouteController::class, 'update']);
        Route::delete('/routes/{route}', [RouteController::class, 'destroy']);

        Route::post('/buses', [BusController::class, 'store']);
        Route::put('/buses/{bus}', [BusController::class, 'update']);
        Route::patch('/buses/{bus}', [BusController::class, 'update']);
        Route::patch('/buses/{bus}/assign-driver', [BusController::class, 'assignDriver']);
        Route::delete('/buses/{bus}/unassign-driver', [BusController::class, 'unassignDriver']);
        Route::delete('/buses/{bus}', [BusController::class, 'destroy']);

        Route::post('/trips', [TripController::class, 'store']);
    });

    Route::middleware('role:admin,driver')->group(function () {
        Route::post('/trips/start', [TripController::class, 'start']);
        Route::post('/trips/{trip}/end', [TripController::class, 'end']);
        Route::post('/trips/{trip}/incident', [TripController::class, 'reportIncident']);
        Route::post('/bus-locations', [BusLocationController::class, 'store']);
    });
});
