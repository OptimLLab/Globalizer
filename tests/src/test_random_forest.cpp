#include <gtest/gtest.h>
#define _USE_MATH_DEFINES
#include <math.h>

#include "RandomForest.h"
#include "RandomForestMethod.h"
#include "MethodFactory.h"
#include "Common.h"

#include "SearchData.h"
#include "Task.h"
#include "Parameters.h"
#include "Trial.h"
#include "Evolvent.h"
#include "EvolventFactory.h"
#include "Calculation.h"
#include "CalculationFactory.h"

#include "ProblemFromFunctionPointers.h"

#include <functional>
#include <limits>
#include <random>
#include <stdexcept>
#include <string>
#include <vector>

#include "test_reset.h"

using namespace std;

// ================================================================
// --- Случайный лес ---
// ================================================================

namespace
{
  /// Выборка функции x0^2 + x1^2 на равномерной сетке в [-1, 1]^2
  void MakeParaboloidSamples(vector<vector<double>>& samples, vector<double>& responses)
  {
    const int gridSize = 21;
    for (int i = 0; i < gridSize; i++)
      for (int j = 0; j < gridSize; j++)
      {
        double x0 = -1.0 + 2.0 * i / (gridSize - 1);
        double x1 = -1.0 + 2.0 * j / (gridSize - 1);
        samples.push_back({ x0, x1 });
        responses.push_back(x0 * x0 + x1 * x1);
      }
  }
}

TEST(RandomForest, is_not_trained_by_default)
{
  RandomForest forest;
  EXPECT_FALSE(forest.IsTrained());
}

TEST(RandomForest, is_trained_after_train)
{
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);

  RandomForest forest;
  forest.Train(samples, responses);
  EXPECT_TRUE(forest.IsTrained());
}

TEST(RandomForest, empty_sample_leaves_forest_untrained)
{
  RandomForest forest;
  forest.Train(vector<vector<double>>(), vector<double>());
  EXPECT_FALSE(forest.IsTrained());
}

TEST(RandomForest, clear_resets_model)
{
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);

  RandomForest forest;
  forest.Train(samples, responses);
  forest.Clear();
  EXPECT_FALSE(forest.IsTrained());
}

TEST(RandomForest, predicts_constant_function)
{
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);
  for (double& r : responses)
    r = 3.5;

  RandomForest forest;
  forest.Train(samples, responses);
  double x[2] = { 0.3, -0.7 };
  EXPECT_FLOAT_EQ(3.5f, static_cast<float>(forest.Predict(x)));
}

TEST(RandomForest, reproduces_paraboloid_shape)
{
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);

  RandomForest forest;
  forest.Train(samples, responses);

  double center[2] = { 0.0, 0.0 };
  double corner[2] = { 0.9, 0.9 };
  double side[2] = { 0.0, 0.9 };
  EXPECT_LT(forest.Predict(center), forest.Predict(side));
  EXPECT_LT(forest.Predict(side), forest.Predict(corner));
  EXPECT_NEAR(0.0, forest.Predict(center), 0.35);
  EXPECT_NEAR(1.62, forest.Predict(corner), 0.4);
}

TEST(RandomForest, matches_opencv_rtrees)
{
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);
  cv::Mat inputs(static_cast<int>(samples.size()), 2, CV_32F);
  cv::Mat outputs(static_cast<int>(responses.size()), 1, CV_32F);
  for (int i = 0; i < inputs.rows; i++)
  {
    inputs.at<float>(i, 0) = static_cast<float>(samples[i][0]);
    inputs.at<float>(i, 1) = static_cast<float>(samples[i][1]);
    outputs.at<float>(i, 0) = static_cast<float>(responses[i]);
  }

  const cv::RNG originalGenerator = cv::theRNG();
  RandomForest forest(30, 6, 10, 0.01, 0, 7);
  forest.Train(samples, responses);
  EXPECT_EQ(originalGenerator.state, cv::theRNG().state);

  auto native = cv::ml::RTrees::create();
  native->setMaxDepth(6);
  native->setMinSampleCount(10);
  native->setRegressionAccuracy(0.01f);
  native->setUseSurrogates(false);
  native->setCVFolds(0);
  native->setActiveVarCount(1);
  native->setTermCriteria(cv::TermCriteria(cv::TermCriteria::MAX_ITER, 30, 0.1));
  cv::theRNG() = cv::RNG(7);
  bool trained = native->train(inputs, cv::ml::ROW_SAMPLE, outputs);
  cv::theRNG() = originalGenerator;
  ASSERT_TRUE(trained);

  for (const auto& point : samples)
  {
    cv::Mat input(1, 2, CV_32F);
    input.at<float>(0, 0) = static_cast<float>(point[0]);
    input.at<float>(0, 1) = static_cast<float>(point[1]);
    EXPECT_DOUBLE_EQ(native->predict(input), forest.Predict(point.data()));
  }
}

TEST(RandomForest, rejects_invalid_training_data)
{
  RandomForest forest;
  EXPECT_THROW(forest.Train({ { 0.0, 1.0 } }, {}), std::invalid_argument);
  EXPECT_THROW(forest.Train({ { 0.0, 1.0 }, { 0.0 } }, { 1.0, 2.0 }), std::invalid_argument);
  EXPECT_THROW(forest.Train({ { 0.0 } }, { MaxDouble }), std::invalid_argument);
  EXPECT_FALSE(forest.IsTrained());
}

TEST(RandomForest, same_seed_gives_same_prediction)
{
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);

  RandomForest forest1(30, 6, 10, 0.01, 0, 7);
  RandomForest forest2(30, 6, 10, 0.01, 0, 7);
  forest1.Train(samples, responses);
  forest2.Train(samples, responses);

  double x[2] = { 0.25, -0.4 };
  EXPECT_DOUBLE_EQ(forest1.Predict(x), forest2.Predict(x));
}

// ================================================================
// --- Метод со случайным лесом ---
// ================================================================

/**
 * \brief Подготовка задачи Растригина для тестов метода со случайным лесом
 */
class MethodRandomForestTest : public ::testing::Test
{
protected:
  IProblem* pProblem;
  Task* pTask;
  SearchData* pData;
  IEvolvent* pEvolvent;
  Calculation* pCalculation;

  static IProblem* CreateRastrigin(int dim)
  {
    return new ProblemFromFunctionPointers(
      dim,
      std::vector<double>(dim, -2.2),
      std::vector<double>(dim, 1.8),
      std::vector<std::function<double(const double*)>>(1, [](const double* y)
        {
          const double pi_ = 3.14159265358979323846;
          double sum = 0.0;
          for (int j = 0; j < parameters.Dimension; j++)
            sum += y[j] * y[j] - 10.0 * cos(2.0 * pi_ * y[j]) + 10.0;
          return sum;
        }),
      true, 0.0, std::vector<double>(dim, 0.0)
    );
  }

  void SetUp() override
  {
    pProblem = nullptr; pTask = nullptr; pData = nullptr;
    pEvolvent = nullptr; pCalculation = nullptr;

    ResetParametersToMethodDefaults(2);
    parameters.TypeMethod = RandomForestMethod;

    ResetCalculationStatics();

    pProblem = CreateRastrigin(2);
    pProblem->Initialize();
    pTask = new Task(pProblem, 0);
    pData = new SearchData(MaxNumOfFunc, DefaultSearchDataSize);
    pEvolvent = EvolventFactory::CreateEvolvent(pTask->GetN(), parameters.m);
    ASSERT_NE(pEvolvent, nullptr);
    pCalculation = CalculationFactory::CreateCalculation(*pTask, pEvolvent);
    ASSERT_NE(pCalculation, nullptr);
  }

  void TearDown() override
  {
    ResetCalculationStatics();
    pCalculation = nullptr;

    if (pEvolvent) { delete pEvolvent; pEvolvent = nullptr; }
    if (pData) { delete pData;     pData = nullptr; }
    if (pTask) { delete pTask;     pTask = nullptr; }
    if (pProblem) { delete pProblem;  pProblem = nullptr; }

    ResetParametersToMethodDefaults(4);
  }

  bool DoIteration(IMethod* method)
  {
    method->CalculateIterationPoints();
    bool isStop = method->CheckStopCondition();
    method->CalculateFunctionals();
    method->EstimateOptimum();
    method->RenewSearchData();
    method->FinalizeIteration();
    return isStop;
  }

  void RunToStop(IMethod* method, int guardLimit = 5000)
  {
    method->FirstIteration();
    bool isStop = false;
    int guard = 0;
    while (!isStop && guard < guardLimit)
    {
      isStop = DoIteration(method);
      guard++;
    }
    ASSERT_LT(guard, guardLimit) << "Метод не остановился за отведенное число итераций";
  }
};

TEST_F(MethodRandomForestTest, can_create_with_correct_values)
{
  ASSERT_NO_THROW(Method_RandomForest m(*pTask, *pData, *pCalculation, *pEvolvent));
}

TEST_F(MethodRandomForestTest, throws_when_period_is_not_positive)
{
  parameters.RandomForestPeriod = 0;
  ASSERT_ANY_THROW(Method_RandomForest m(*pTask, *pData, *pCalculation, *pEvolvent));
}

TEST_F(MethodRandomForestTest, throws_when_local_iteration_is_not_positive)
{
  parameters.RandomForestLocalIteration = 0;
  ASSERT_ANY_THROW(Method_RandomForest m(*pTask, *pData, *pCalculation, *pEvolvent));
  parameters.RandomForestLocalIteration = -5;
  ASSERT_ANY_THROW(Method_RandomForest m(*pTask, *pData, *pCalculation, *pEvolvent));
}

TEST_F(MethodRandomForestTest, factory_creates_random_forest_method)
{
  IMethod* m = MethodFactory::CreateMethod(*pTask, *pData, *pCalculation, *pEvolvent);
  ASSERT_NE(m, nullptr);
  EXPECT_NE(dynamic_cast<Method_RandomForest*>(m), nullptr);
  delete m;
}

TEST_F(MethodRandomForestTest, type_method_parses_from_string)
{
  parameters.TypeMethod = std::string("RandomForestMethod");
  EXPECT_EQ(RandomForestMethod, (ETypeMethod)parameters.TypeMethod);
  parameters.TypeMethod = StandartMethod;
  parameters.TypeMethod = std::string("4");
  EXPECT_EQ(RandomForestMethod, (ETypeMethod)parameters.TypeMethod);
  EXPECT_EQ("RandomForestMethod", (std::string)parameters.TypeMethod);
}

TEST_F(MethodRandomForestTest, no_local_search_before_first_period)
{
  parameters.RandomForestPeriod = 1000;
  parameters.MaxNumOfPoints = 200;
  Method_RandomForest method(*pTask, *pData, *pCalculation, *pEvolvent);
  RunToStop(&method);
  EXPECT_EQ(0, method.GetNumberLocalMethodtStart());
  EXPECT_EQ(0, method.GetLocalPointCount());
}

TEST_F(MethodRandomForestTest, starts_local_method_from_forest_candidates)
{
  parameters.RandomForestPeriod = 50;
  parameters.MaxNumOfPoints = 1500;
  Method_RandomForest method(*pTask, *pData, *pCalculation, *pEvolvent);
  RunToStop(&method);
  EXPECT_GT(method.GetNumberLocalMethodtStart(), 0);
  EXPECT_GT(method.GetLocalPointCount(), 0);
}

TEST_F(MethodRandomForestTest, finds_rastrigin_minimum)
{
  parameters.RandomForestPeriod = 50;
  parameters.Epsilon = 0.001;
  Method_RandomForest method(*pTask, *pData, *pCalculation, *pEvolvent);
  RunToStop(&method);

  Trial* best = method.GetOptimEstimation();
  ASSERT_NE(best, nullptr);
  EXPECT_EQ(0, best->index);
  EXPECT_LT(best->FuncValues[0], 0.001);
  EXPECT_NEAR(0.0, best->y[0], 0.01);
  EXPECT_NEAR(0.0, best->y[1], 0.01);
}

/**
 * Поиск минимума задачи Стронгина с тремя ограничениями
 */
TEST_F(MethodRandomForestTest, finds_minimum_of_constrained_problem)
{
  TearDown();
  ResetParametersToMethodDefaults(2);
  parameters.TypeMethod = RandomForestMethod;
  parameters.RandomForestPeriod = 50;
  parameters.Epsilon = 0.001;
  parameters.r = 3;

  pProblem = new ProblemFromFunctionPointers(2, { 0.0, -1.0 }, { 4.0, 3.0 },
    std::vector<std::function<double(const double*)>>({
      [](const double* y) { return 0.01 * ((y[0] - 2.2) * (y[0] - 2.2) + (y[1] - 1.2) * (y[1] - 1.2) - 2.25); },
      [](const double* y) { return 100.0 * (1.0 - ((y[0] - 2.0) / 1.2) * ((y[0] - 2.0) / 1.2) - (y[1] / 2.0) * (y[1] / 2.0)); },
      [](const double* y) { return 10.0 * (y[1] - 1.5 - 1.5 * sin(6.283 * (y[0] - 1.75))); },
      [](const double* y)
      {
        double t1 = pow(0.5 * y[0] - 0.5, 4.0);
        double t2 = pow(y[1] - 1.0, 4.0);
        return -((1.5 * y[0] * y[0] * exp(1.0 - y[0] * y[0] - 20.25 * (y[0] - y[1]) * (y[0] - y[1]))) + t1 * t2 * exp(2.0 - t1 - t2));
      } }),
    true, -1.489444, { 0.941176, 0.941176 });
  pProblem->Initialize();
  pTask = new Task(pProblem, 0);
  pData = new SearchData(MaxNumOfFunc, DefaultSearchDataSize);
  pEvolvent = EvolventFactory::CreateEvolvent(pTask->GetN(), parameters.m);
  pCalculation = CalculationFactory::CreateCalculation(*pTask, pEvolvent);

  Method_RandomForest method(*pTask, *pData, *pCalculation, *pEvolvent);
  RunToStop(&method);

  Trial* best = method.GetOptimEstimation();
  ASSERT_NE(best, nullptr);
  EXPECT_EQ(3, best->index);
  EXPECT_NEAR(-1.489444, best->FuncValues[3], 0.001);
  EXPECT_GT(method.GetNumberLocalMethodtStart(), 0);
}

/**
 * Проверяем, что невычислимые точки локального поиска не добавляются в историю
 */
TEST_F(MethodRandomForestTest, skips_uncomputable_local_point)
{
  for (unsigned seed : { 1u, 2u, 4u, 5u })
  {
    TearDown();
    ResetParametersToMethodDefaults(2);
    parameters.TypeMethod = RandomForestMethod;
    parameters.RandomForestPeriod = 50;
    parameters.MaxNumOfPoints = 5000;

    std::mt19937 generator(seed);
    pProblem = new ProblemFromFunctionPointers(2, { -2.2, -2.2 }, { 1.8, 1.8 },
      std::vector<std::function<double(const double*)>>(1, [&generator](const double* y)
        {
          if (std::fabs(y[0]) < 1.5 && std::fabs(y[1]) < 1.5 && generator() % 2 == 0)
            return MaxDouble;
          const double pi_ = 3.14159265358979323846;
          double sum = 0.0;
          for (int j = 0; j < 2; j++)
            sum += y[j] * y[j] - 10.0 * cos(2.0 * pi_ * y[j]) + 10.0;
          return sum;
        }));
    pProblem->Initialize();
    pTask = new Task(pProblem, 0);
    pData = new SearchData(MaxNumOfFunc, DefaultSearchDataSize);
    pEvolvent = EvolventFactory::CreateEvolvent(pTask->GetN(), parameters.m);
    pCalculation = CalculationFactory::CreateCalculation(*pTask, pEvolvent);

    Method_RandomForest method(*pTask, *pData, *pCalculation, *pEvolvent);
    ASSERT_NO_THROW(RunToStop(&method)) << "Начальное значение генератора = " << seed;
    EXPECT_GT(method.GetNumberLocalMethodtStart(), 0) << "Начальное значение генератора = " << seed;

    for (Trial* trial : pData->GetTrials())
    {
      if (trial->TypeColor == 3)
      {
        ASSERT_GE(trial->index, 0);
        EXPECT_LT(trial->FuncValues[trial->index], 1.7e308) << "Начальное значение генератора = " << seed;
      }
    }
  }
}

// Проверяем передачу параметров метода в случайный лес
TEST_F(MethodRandomForestTest, uses_configured_forest_parameters)
{
  parameters.RandomForestTreeCount = 7;
  parameters.RandomForestMaxDepth = 3;
  parameters.RandomForestMinSampleCount = 4;
  parameters.RandomForestRegressionAccuracy = 0.02;
  class InspectableMethod : public Method_RandomForest
  {
  public:
    using Method_RandomForest::Method_RandomForest;
    using Method_RandomForest::TrainForest;
    using Method_RandomForest::forest;
  };
  InspectableMethod method(*pTask, *pData, *pCalculation, *pEvolvent);
  vector<vector<double>> samples;
  vector<double> responses;
  MakeParaboloidSamples(samples, responses);
  // Вставляем точки в обратном порядке, так как обучение читает историю с конца
  for (size_t i = samples.size(); i > 0; i--)
  {
    Trial* trial = new Trial();
    trial->y[0] = samples[i - 1][0];
    trial->y[1] = samples[i - 1][1];
    trial->index = 0;
    trial->FuncValues[0] = responses[i - 1];
    pData->GetTrials().push_back(trial);
  }
  method.TrainForest();
  RandomForest expected(7, 3, 4, 0.02);
  expected.Train(samples, responses);
  ASSERT_TRUE(method.forest.IsTrained());
  for (const auto& point : samples)
    EXPECT_DOUBLE_EQ(expected.Predict(point.data()), method.forest.Predict(point.data()));
}

TEST_F(MethodRandomForestTest, rejects_invalid_forest_parameters)
{
  parameters.RandomForestTreeCount = 0;
  EXPECT_THROW(Method_RandomForest(*pTask, *pData, *pCalculation, *pEvolvent), std::invalid_argument);
  parameters.RandomForestTreeCount = 10;
  parameters.RandomForestMaxDepth = -1;
  EXPECT_THROW(Method_RandomForest(*pTask, *pData, *pCalculation, *pEvolvent), std::invalid_argument);
  parameters.RandomForestMaxDepth = 6;
  parameters.RandomForestMinSampleCount = 0;
  EXPECT_THROW(Method_RandomForest(*pTask, *pData, *pCalculation, *pEvolvent), std::invalid_argument);
  parameters.RandomForestMinSampleCount = 10;
  for (double value : { -0.01, std::numeric_limits<double>::infinity(), std::numeric_limits<double>::quiet_NaN() })
  {
    parameters.RandomForestRegressionAccuracy = value;
    EXPECT_THROW(Method_RandomForest(*pTask, *pData, *pCalculation, *pEvolvent), std::invalid_argument);
  }
  parameters.RandomForestRegressionAccuracy = 0.0;
  EXPECT_NO_THROW(Method_RandomForest(*pTask, *pData, *pCalculation, *pEvolvent));
}
