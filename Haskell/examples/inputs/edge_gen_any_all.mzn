array[1..3] of var 1..3: q;

constraint allDifferent(q);
constraint q[1] = 3;
constraint all(i in 1..2)(q[i] > q[i + 1]);
constraint any(i in 1..3)(q[i] = 1);
constraint max(q) = 3;
constraint min(q) = 1;

solve satisfy;
