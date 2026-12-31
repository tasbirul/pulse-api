# What the role may do to deploy: run a shell script, through SSM, on the
# production app server and no other. That is effectively root on that server.

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "deploy" {
  # SendCommand is checked against both the document and the target instance.
  statement {
    sid       = "UseTheShellScriptDocument"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:aws:ssm:${var.region}::document/AWS-RunShellScript"]
  }

  statement {
    sid       = "OnlyOnTheProductionAppServer"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:aws:ec2:${var.region}:${data.aws_caller_identity.current.account_id}:instance/*"]

    dynamic "condition" {
      for_each = { Project = "pulse-api", Environment = "production", Role = "app" }

      content {
        test     = "StringEquals"
        variable = "ssm:resourceTag/${condition.key}"
        values   = [condition.value]
      }
    }
  }

  # Finding the server and reading the result cannot be limited by resource.
  statement {
    sid       = "FindServerAndReadResult"
    actions   = ["ec2:DescribeInstances", "ssm:GetCommandInvocation"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "deploy-through-ssm"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.deploy.json
}
