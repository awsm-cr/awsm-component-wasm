require "../../../spec_helper"

private alias AST = Awsm::Component::AST
private alias ComponentNames = Awsm::Component::Binary::ComponentNames

describe Awsm::Component::Binary::ComponentNames do
  it "round-trips names" do
    names = ComponentNames.new("app")
    names.items[AST::Sort::Func] = {3_u32 => "run", 1_u32 => "stop"}
    names.items[AST::CoreSort::Memory] = {0_u32 => "memory"}
    decoded = ComponentNames.of(AST::Component.new << names.to_section).not_nil!
    decoded.name.should eq "app"
    decoded.items.should eq names.items
  end

  it "ignores missing and malformed sections" do
    ComponentNames.of(AST::Component.new).should be_nil
    ComponentNames.of(AST::Component.new << AST::CustomSection.new("component-name", Bytes[9, 0])).should be_nil
    expect_raises(Awsm::Error::ParseError) { ComponentNames.decode(Bytes[0, 5]) }
  end
end
