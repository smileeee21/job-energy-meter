///|
// Timestamps are UTC epoch minutes. The CLI validates input before calling this package.
#derive(FromJson)
struct Reading {
  minute : Int32
  wh : Int32
}

///|
#derive(FromJson)
struct Job {
  id : String
  start : Int32
  end : Int32
}

///|
#derive(FromJson)
struct Input {
  readings : Array[Reading]
  jobs : Array[Job]
  rate : Int32
  gap : Int32
}

///|
#derive(ToJson)
struct JobBill {
  id : String
  mut allocated_wh : Double
  mut estimated_cny : Double
  mut single_minutes : Int32
  mut overlap_minutes : Int32
  mut missing_minutes : Int32
  mut complete : Bool
}

///|
#derive(ToJson)
struct Segment {
  start_minute : Int32
  end_minute : Int32
  job_ids : Array[String]
  kind : String
  meter_pair_index : Int32?
  wh : Double?
}

///|
#derive(ToJson)
struct MeterGap {
  start_minute : Int32
  end_minute : Int32
  reason : String
  withheld_wh : Double?
}

///|
#derive(ToJson)
struct Report {
  jobs : Array[JobBill]
  segments : Array[Segment]
  meter_gaps : Array[MeterGap]
  observed_positive_delta_wh : Double
  allocated_wh : Double
  idle_wh : Double
  overlap_wh : Double
  long_gap_wh : Double
}

///|
fn account(input : Input) -> Report {
  let boundaries : Array[Int32] = []
  let bills : Array[JobBill] = []
  let gaps : Array[MeterGap] = []
  let segments : Array[Segment] = []
  let readings = input.readings
  let mut positive = 0.0
  let mut gap_wh = 0.0
  for i, reading in readings {
    boundaries.push(reading.minute)
    if i > 0 {
      let previous = readings[i - 1]
      let delta = reading.wh - previous.wh
      if delta < 0 {
        gaps.push({
          start_minute: previous.minute,
          end_minute: reading.minute,
          reason: "counter_reset",
          withheld_wh: None,
        })
      } else {
        positive += delta.to_double()
        if reading.minute - previous.minute > input.gap {
          gap_wh += delta.to_double()
          gaps.push({
            start_minute: previous.minute,
            end_minute: reading.minute,
            reason: "long_gap",
            withheld_wh: Some(delta.to_double()),
          })
        }
      }
    }
  }
  for job in input.jobs {
    boundaries.push(job.start)
    boundaries.push(job.end)
    bills.push({
      id: job.id,
      allocated_wh: 0.0,
      estimated_cny: 0.0,
      single_minutes: 0,
      overlap_minutes: 0,
      missing_minutes: 0,
      complete: true,
    })
  }
  boundaries.sort()
  let mut meter = -1
  let mut idle = 0.0
  let mut overlap = 0.0
  let mut allocated = 0.0
  for i = 1; i < boundaries.length(); i = i + 1 {
    let left = boundaries[i - 1]
    let right = boundaries[i]
    if right == left {
      continue
    }
    while meter + 1 < readings.length() && readings[meter + 1].minute <= left {
      meter += 1
    }
    let duration = right - left
    let active : Array[Int32] = []
    let ids : Array[String] = []
    for j, job in input.jobs {
      if job.start <= left && left < job.end {
        active.push(j)
        ids.push(job.id)
      }
    }
    let mut kind = "outside_meter"
    let mut pair : Int32? = None
    let mut energy : Double? = None
    if meter >= 0 && meter + 1 < readings.length() {
      let a = readings[meter]
      let b = readings[meter + 1]
      let delta = b.wh - a.wh
      let span = b.minute - a.minute
      pair = Some(meter)
      if delta < 0 {
        kind = "counter_reset"
      } else if span > input.gap {
        kind = "long_gap"
      } else {
        let slice = delta.to_double() * duration.to_double() / span.to_double()
        energy = Some(slice)
        if active.length() == 0 {
          kind = "idle"
          idle += slice
        } else if active.length() == 1 {
          kind = "single"
          let bill = bills[active[0]]
          bill.single_minutes += duration
          bill.allocated_wh += slice
          allocated += slice
        } else {
          kind = "overlap"
          overlap += slice
          for j in active {
            bills[j].overlap_minutes += duration
          }
        }
      }
    }
    if energy is None {
      for j in active {
        bills[j].missing_minutes += duration
      }
    }
    segments.push({
      start_minute: left,
      end_minute: right,
      job_ids: ids,
      kind,
      meter_pair_index: pair,
      wh: energy,
    })
  }
  for bill in bills {
    bill.complete = bill.overlap_minutes == 0 && bill.missing_minutes == 0
    bill.estimated_cny = bill.allocated_wh * input.rate.to_double() / 100000.0
  }
  {
    jobs: bills,
    segments,
    meter_gaps: gaps,
    observed_positive_delta_wh: positive,
    allocated_wh: allocated,
    idle_wh: idle,
    overlap_wh: overlap,
    long_gap_wh: gap_wh,
  }
}
