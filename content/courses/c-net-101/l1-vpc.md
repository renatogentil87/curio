# Amazon VPC: your private network

An Amazon Virtual Private Cloud (VPC) is a logically isolated network that you
define inside an AWS Region. You choose its IP address range, split it into
subnets, and decide how traffic gets in and out. Almost every other AWS
networking service in this course attaches to a VPC, so this is the foundation.

## The building blocks

**CIDR block.** When you create a VPC you give it an IPv4 range in CIDR
notation, for example `10.0.0.0/16`. The block can be as large as `/16` (65,536
addresses) or as small as `/28` (16 addresses). Plan it so it does not overlap
with other networks you may want to connect later, such as another VPC or your
office network.

**Subnets.** A subnet is a slice of the VPC's range that lives in exactly one
Availability Zone. To survive the loss of one AZ, you place subnets in at least
two. AWS reserves 5 addresses in every subnet (the first four and the last
one), so a `/24` gives you 251 usable addresses, not 256.

**Route tables.** Every subnet is associated with a route table, which decides
where traffic for each destination goes. Every route table has a `local` route
that lets all subnets in the VPC reach each other.

**Internet gateway.** An internet gateway lets resources in the VPC reach the
internet and be reached from it. A subnet is called *public* when its route
table sends `0.0.0.0/0` to an internet gateway. A subnet without that route is
*private*.

## Getting out of a private subnet

Resources in private subnets often still need to call AWS services or download
updates. There are two common ways:

- **NAT gateway**: placed in a public subnet, it lets private resources start
  connections to the internet while blocking connections started from outside.
  It is billed per hour and per gigabyte processed.
- **VPC endpoints**: private connections to AWS services that never touch the
  internet. *Gateway endpoints* (for Amazon S3 and Amazon DynamoDB) are entries
  in a route table and have no hourly charge. *Interface endpoints* place a
  network interface with a private IP in your subnet for services such as
  Amazon ECR or CloudWatch Logs, and are billed per hour per Availability Zone.

## Controlling traffic

| | Security group | Network ACL |
|---|---|---|
| Applies to | A network interface (an instance, a task, a load balancer) | A whole subnet |
| State | Stateful: return traffic is allowed automatically | Stateless: return traffic needs its own rule |
| Rules | Allow rules only | Allow and deny rules, evaluated in number order |

A useful pattern is to reference one security group from another instead of
using IP ranges. For example, "the application servers accept port 8000 only
from the load balancer's security group" keeps working when IP addresses change.

## Try it

This creates a small VPC and one subnet with the AWS CLI. Replace the region
and Availability Zone with your own, and delete the resources when you finish.

```bash
aws ec2 create-vpc --cidr-block 10.0.0.0/16 --region ca-central-1
aws ec2 create-subnet --vpc-id <vpc-id> --cidr-block 10.0.1.0/24 \
  --availability-zone ca-central-1a --region ca-central-1
```

## Key points

- A VPC is regional; each subnet is in one Availability Zone.
- Public versus private is decided by the route table, not by a setting on the
  subnet.
- Security groups are stateful and attach to resources; network ACLs are
  stateless and attach to subnets.
- VPC endpoints let private subnets reach AWS services without the internet.

*Sample content for the Curio learning platform. Check the Amazon VPC User
Guide for current limits and pricing.*
