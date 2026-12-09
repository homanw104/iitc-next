# Changelog

## v2.4.1

* Support new OAuth flow for signing in
* Added more beacon ornaments
* Added artifact detail display in portal detail pane
* Added an option to refresh upon moving
* Fixed CartoDB layers by adding a free API key
* Fixed possible display glitches from player activity plugin

## v2.4.0

* Huge improvements in performance
* Added touchpad zoom gesture support
* Added user location layer
* Improved label text readability
* Other minor improvements

## v2.3.0

* Added new map tiles options
* Added map provider credits on screen
* Added a brand-new set of map provider icons
* Improved imagery selection pane display on mobile devices
* Improved navigation experience on complicated terrains
* Improved redeem functionality by displaying a formatted result
* Improved position permission management on Android
* Fixed double tap gestures selecting a portal when the user is trying to zoom in
* Fixed portals displaying at a fallback position when using terrain tiles
* Fixed occasional camera height bumps when restoring the last view when initiating
* Fixed the error that would happen when the user logs in
* Other minor improvements

## v2.2.2

* Improved label display and hide sequence
* Fixed the portal detail pane not showing details
* Other minor improvements

## v2.2.1

* Improved the responsiveness of the splash screen
* Fixed the splash screen not showing messages when using default settings
* Other minor improvements

## v2.2.0

* Added a splash screen for initial loading
* Added total conversion of the login page
* Improved clicking on portals responsiveness
* Improved portal label display
* Improved portal display behind the terrain
* Improved pinch gesture recognition
* Improved logging messages display
* Improved player activity marker clarity
* Fixed tilting from causing the camera to glitch
* Fixed log export on Android
* Other performance improvements
* Other minor improvements
 
## v2.1.0

* Added fullscreen (edge-to-edge) support
* Added quality options for Google 3D Tiles
* Added an option to darken Google 3D Tiles for better visibility on portals
* Added a link to directly open the portal in Ingress
* Added a separate layer for player activity paths
* Fixed zooming and tilting pierced through the ground
* Other minor improvements

## v2.0.0

* Added Google 3D terrain tiles option, just like Google Earth
* Removed tilt degree limitations, now you can set tilt to any degree
* Portals are now occlusive behind the terrain and buildings
* Huge performance improvements rendering portals when using 3D terrain
* Fixed tilting gestures not using the correct center point
* Fixed panning gestures falling back to camera look around
* Fixed clicking on portals not responding by increasing the pan gesture threshold
* Fixed fields not showing on complex 3D terrain

## v1.5.0

* Added about pane
* Added settings pane
* Added logging and export settings
* Added refresh interval settings
* Added close and back buttons to game detail panes
* Improved performance showing portal labels
* Improved performance zooming in and out
* Fixed player's latest activity showing at the wrong end
* Fixed the player activity trail by disabling detection on fields and links destruction

## v1.4.2

* Fixed tiles not loading when the user login for the first time
* Signed the app bundle for Android

## v1.4.0

* Clamped everything to the ground
* Everything is rendered correctly with terrain on
* Highlight Draw Lines and Delete Lines icon when they are active

## v1.3.0

* Added Cross Lines plugin
* Added Done Lines plugin
* Added markers when drawing lines
* Added app icons
* Draw lines plugin now ignores touch gestures
* Fixed portal detail pane not showing details

## v1.2.0

* Improved performance
* Added iOS project support
* Added zoom, tilt and rotate gestures for touch devices with huge improvements
* Comm messages now can select the related portal
* Comm pane now shows the messages in a range of at least 5 kilometers
* Fixed undefined portal image requests
* Other minor improvements

## v1.1.0

* Added "Draw Lines" plugin with import/export
* Base layer chooser now remembers your choice
* Comm pane now shows messages only in viewport bounds
* Zooming gestures now use touch position as the center point
* Plugin Pane now shows the description instead of ID
* Fixed Player Activity plugin not deinitialized properly
* Fixed Player Activity plugin tooltips not updated over time
* Fixed Player Activity plugin tooltips distorted at the right screen edge
* Other minor improvements

## v1.0.3

* Player Activity Plugin: Added hover for detail
* Player Activity Plugin: Improved clustering logic
* Remember the layer chooser scroll position
* Disabled the cookie consent dialog when initiating the app
* UI components refactor and other improvements

## v1.0.2

* Added the "Get Location" button
* Added plugin support (currently only for browser)
* Added "Player Activity" plugin
* Added "Sample Plugin" plugin
* Update Gaode map tiles API
* Refactor and other improvements

## v1.0.1

* Added comm detail pane
* Added game detail pane
* Improved soft reload logic by removing tiles in view
* Improved copy intel link functionality
* Fixed the hardcoded useragent when logging in

## v1.0.0

* Added Android support
* Added Gaode map imagery options
* Added a refresh button (soft reload)
* Improved gestures on mobile devices
