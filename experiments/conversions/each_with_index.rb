iteration(:each_with_position, receiver: :array, yields: [:element, :int]) do |values, item, index, body|
  <<~RUST.chomp
    for (r2r_index, #{item}) in (#{values}).iter().enumerate() {
      let #{index} = i64::try_from(r2r_index).expect("index outside i64 range");
      #{body}
    }
  RUST
end
