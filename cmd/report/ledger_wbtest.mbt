///|
fn reading(minute : Int32, wh : Int32) -> Reading {
  { minute, wh, }
}

///|
fn job(id : String, start : Int32, end : Int32) -> Job {
  { id, start, end, }
}

///|
fn fixture(readings : Array[Reading], jobs : Array[Job]) -> Report {
  account({ readings, jobs, gap: 10, rate: 80, })
}

///|
test "midnight, overlap, long gap: reconcile every positive Wh" {
  // Minute 10 is midnight, so A spans two dates just as in the JSON example.
  let r = fixture(
    [
      reading(0, 10000),
      reading(10, 10100),
      reading(20, 10200),
      reading(50, 10500),
      reading(60, 10600),
      reading(70, 10700),
    ],
    [job("A", 5, 20), job("B", 15, 55), job("C", 60, 70)],
  )
  assert_eq(r.jobs[0].allocated_wh, 100.0)
  assert_eq(r.jobs[0].estimated_cny, 0.08)
  assert_eq(r.jobs[0].overlap_minutes, 5)
  assert_false(r.jobs[0].complete)
  assert_eq(r.jobs[1].missing_minutes, 30)
  assert_eq(r.jobs[1].allocated_wh, 50.0)
  assert_eq(r.jobs[2].estimated_cny, 0.08)
  assert_true(r.jobs[2].complete)
  assert_eq(r.allocated_wh, 250.0)
  assert_eq(r.idle_wh, 100.0)
  assert_eq(r.overlap_wh, 50.0)
  assert_eq(r.long_gap_wh, 300.0)
  assert_eq(
    r.observed_positive_delta_wh,
    r.allocated_wh + r.idle_wh + r.overlap_wh + r.long_gap_wh,
  )
}

///|
test "touching half-open tasks do not share energy" {
  let r = fixture([reading(0, 20), reading(10, 120)], [
    job("A", 0, 4),
    job("B", 4, 10),
  ])
  assert_eq(r.jobs[0].allocated_wh, 40.0)
  assert_eq(r.jobs[1].allocated_wh, 60.0)
  assert_eq(r.overlap_wh, 0.0)
  assert_eq(r.segments.length(), 2)
}

///|
test "counter reset invalidates one pair and resumes at next pair" {
  let r = fixture([reading(0, 900), reading(10, 5), reading(20, 25)], [
    job("A", 0, 20),
  ])
  assert_eq(r.jobs[0].allocated_wh, 20.0)
  assert_eq(r.jobs[0].missing_minutes, 10)
  assert_eq(r.meter_gaps[0].reason, "counter_reset")
  assert_true(r.meter_gaps[0].withheld_wh is None)
}

///|
test "outside the meter window no electricity can be attributed" {
  let r = fixture([reading(5, 0), reading(10, 0)], [job("A", 0, 14)])
  assert_eq(r.jobs[0].missing_minutes, 9)
  assert_eq(r.jobs[0].single_minutes, 5)
  assert_false(r.jobs[0].complete)
  assert_eq(r.jobs[0].estimated_cny, 0.0)
}

///|
test "sparse long gap with multiple jobs carries its delta only once" {
  let r = fixture([reading(0, 20), reading(12, 100)], [
    job("A", 2, 11),
    job("B", 5, 9),
  ])
  assert_eq(r.long_gap_wh, 80.0)
  assert_eq(r.overlap_wh, 0.0)
  assert_eq(r.jobs[0].missing_minutes, 9)
  assert_eq(r.jobs[1].missing_minutes, 4)
}

///|
test "no readings or one reading cannot establish a delta" {
  for readings in [[], [reading(4, 30)]] {
    let r = fixture(readings, [job("A", 0, 10)])
    assert_eq(r.jobs[0].missing_minutes, 10)
    assert_eq(r.observed_positive_delta_wh, 0.0)
  }
}

///|
test "three-way overlap held once; fractions retain precision" {
  let r = fixture([reading(0, 0), reading(3, 10)], [
    job("A", 0, 3),
    job("B", 1, 2),
    job("C", 1, 2),
  ])
  assert_true(r.overlap_wh > 3.3333 && r.overlap_wh < 3.3334)
  assert_eq(r.jobs[2].allocated_wh, 0.0)
  assert_eq(r.jobs[0].overlap_minutes, 1)
  assert_eq(r.allocated_wh + r.overlap_wh, 10.0)
}
