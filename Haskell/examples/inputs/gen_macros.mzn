int: n = 4;
array[1..n] of var 1..n: q;

constraint allDifferent(q);
constraint all(i in 1..n-1)(q[i] < q[i + 1]);
constraint sum(i in 1..n)(q[i]) = 10;

solve satisfy;
