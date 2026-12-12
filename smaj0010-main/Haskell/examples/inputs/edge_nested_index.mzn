array[1..3] of var 1..3: q;

constraint q[1] = 2;
constraint q[q[1]] = 3;
constraint allDifferent(q);

solve satisfy;
