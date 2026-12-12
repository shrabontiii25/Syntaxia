int: k = 4;
var 1..3: x;
var 1..3: y;

constraint x + y <= 4;

solve maximize k * x - y;
