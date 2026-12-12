int: n = 3;
int: m = 2;
array[1..n] of var -m..n: q;
var m..n: x;

constraint q[1] = -m;
constraint q[2] = n;
constraint q[3] = m;
constraint x != m;
constraint allDifferent(q);
constraint sum(q) = 3;

solve satisfy;
