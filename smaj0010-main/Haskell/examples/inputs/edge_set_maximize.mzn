var {-3, 1, 5, 7}: x;
var {-2, 4}: y;

constraint x + y < 6;

solve maximize x - y;
