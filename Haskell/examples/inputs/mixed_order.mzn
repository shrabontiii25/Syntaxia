var 1..3: x;
int: m = 2;
var 1..m: y;
array[1..m] of var 1..3: a;

constraint x + y = 5;
constraint sum(a) = 6;

solve satisfy;
