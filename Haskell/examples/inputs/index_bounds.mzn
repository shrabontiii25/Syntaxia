int: n = 3;
array[1..n] of var 1..n: a;

constraint all(i in 1..n)(a[i + 1] > 0);

solve satisfy;
