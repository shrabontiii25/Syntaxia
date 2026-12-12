var 0..5: x;
var 0..5: y;
var 0..5: z;

constraint all([x+1=2, y+2=4]);
constraint any([z = 9, z > 1]);
constraint sum([x, y, z]) = 6;
constraint min([x, y, z]) = 1;
constraint max([x, y, z]) = 3;
constraint allDifferent([x, y, z]);

solve satisfy;
