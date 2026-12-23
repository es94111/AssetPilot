package store

// OpenWithTimeout lets external tests use a slower CI database without
// changing the application API or its connection deadline.
var OpenWithTimeout = open
